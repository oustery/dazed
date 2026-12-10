import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart'
    show ChangeNotifier, NavigatorObserver, Route;

/// Журнал приложения (v0.1.13, «вкладка лога в настройках»).
///
/// Единая точка записи всего происходящего: HTTP-запросы и ответы,
/// операции провайдеров, загрузки, библиотека, навигация, жизненный цикл,
/// необработанные ошибки. Полный лог хранится в двух местах:
/// - кольцевой буфер в памяти (последние [capacity] записей) — для экрана;
/// - файл log.jsonl в каталоге поддержки (JSONL, ротация по размеру) —
///   лог переживает перезапуск приложения.
///
/// Приватность: журнал содержит адреса ссылок и статусы запросов — это
/// его назначение (полевая диагностика v0.1.1–v0.1.12 требовала именно
/// адресов и деталей). Журнал не покидает устройство, пока пользователь
/// сам не нажмёт «Копировать» или «Экспорт».
///
/// Журнал никогда не бросает: сбои записи на диск гасятся и отражаются
/// флагом [fileOk], ошибки парсинга старого файла — просто обрезка хвоста.

/// Уровень записи журнала.
enum LogLevel {
  debug('D'),
  info('I'),
  warning('W'),
  error('E');

  const LogLevel(this.label);
  final String label;
}

/// Категория записи (колонка фильтра на экране журнала).
enum LogCategory {
  app('app'),
  lifecycle('life'),
  navigation('nav'),
  http('http'),
  provider('prov'),
  library('lib'),
  downloads('dl'),
  update('upd');

  const LogCategory(this.label);
  final String label;
}

/// Одна запись журнала.
class LogEntry {
  LogEntry({
    required this.seq,
    required this.ts,
    required this.level,
    required this.category,
    required this.message,
    this.detail,
  });

  factory LogEntry.fromJson(Map<String, dynamic> json) => LogEntry(
    seq: (json['s'] as num?)?.toInt() ?? 0,
    // Время хранится в UTC, показывается локальным (часовой пояс устройства).
    ts: (DateTime.tryParse(json['t'] as String? ?? '') ?? DateTime.now())
        .toLocal(),
    level:
        LogLevel.values.elementAtOrNull((json['l'] as num?)?.toInt() ?? 1) ??
        LogLevel.info,
    category:
        LogCategory.values.elementAtOrNull((json['c'] as num?)?.toInt() ?? 0) ??
        LogCategory.app,
    message: json['m'] as String? ?? '',
    detail: json['x'] as String?,
  );

  final int seq;
  final DateTime ts;
  final LogLevel level;
  final LogCategory category;
  final String message;

  /// Многострочная подробность (stack trace, цепочка редиректов, тело
  /// ошибки). Не показывается в строке списка — по тапу на запись.
  final String? detail;

  Map<String, dynamic> toJson() => {
    's': seq,
    't': ts.toUtc().toIso8601String(),
    'l': level.index,
    'c': category.index,
    'm': message,
    if (detail != null) 'x': detail,
  };

  /// Строка списка: `13:59:01.123 [E][http] сообщение`.
  String formatLine() {
    final hh = ts.hour.toString().padLeft(2, '0');
    final mm = ts.minute.toString().padLeft(2, '0');
    final ss = ts.second.toString().padLeft(2, '0');
    final ms = ts.millisecond.toString().padLeft(3, '0');
    return '$hh:$mm:$ss.$ms [${level.label}][${category.label}] $message';
  }

  /// Полный формат для копирования/экспорта (с датой и подробностью).
  String formatFull() {
    final date =
        '${ts.year}-${_p2(ts.month)}-${_p2(ts.day)} ${formatLine().split(' ').first}';
    final head = '#$seq $date [${level.label}][${category.label}] $message';
    final detail = this.detail;
    if (detail == null || detail.isEmpty) return head;
    return '$head\n${detail.split('\n').map((l) => '     $l').join('\n')}';
  }

  static String _p2(int v) => v.toString().padLeft(2, '0');
}

/// Журнал приложения: кольцевой буфер + JSONL-файл.
class LogService extends ChangeNotifier {
  LogService({
    int capacity = 6000,
    File? file,
    int fileMaxBytes = 2000000,
    this.appVersion,
  }) : _capacity = capacity,
       _file = file,
       _fileMaxBytes = fileMaxBytes {
    _loadTail();
  }

  /// Процессный синглтон: HTTP-клиент и движки не знают про Riverpod.
  static LogService? _i;

  /// Глобальный экземпляр. До [init] живёт без файла (тесты, ранние записи).
  static LogService get I => _i ??= LogService();

  /// Инициализация с каталогом поддержки (вызывается в main()).
  static Future<void> init({
    required Directory dir,
    String? appVersion,
    int capacity = 6000,
  }) async {
    _i = LogService(
      capacity: capacity,
      file: File('${dir.path}/log.jsonl'),
      appVersion: appVersion,
    );
  }

  /// Тестовый сброс синглтона (widget-тесты берут свежий экземпляр).
  static void resetForTests() {
    _i?.dispose();
    _i = null;
  }

  final int _capacity;
  final File? _file;
  final int _fileMaxBytes;
  final String? appVersion;

  final List<LogEntry> _entries = [];
  int _nextSeq = 1;
  int _dropped = 0;
  bool _fileOk = true;
  bool _flushScheduled = false;
  final List<String> _pendingLines = [];

  /// Записи буфера (от старых к новым).
  List<LogEntry> get entries => List.unmodifiable(_entries);

  /// Сколько старых записей вытеснено из буфера (для пометки об обрезке).
  int get dropped => _dropped;

  /// Полна ли буферизация (есть вытесненные записи).
  bool get isTruncated => _dropped > 0;

  /// Ёмкость буфера.
  int get capacity => _capacity;

  /// Доступен ли файл журнала на диске.
  bool get fileOk => _fileOk;

  void log(
    LogLevel level,
    LogCategory category,
    String message, [
    Object? detail,
  ]) {
    final entry = LogEntry(
      seq: _nextSeq++,
      ts: DateTime.now(),
      level: level,
      category: category,
      message: message,
      detail: detail?.toString(),
    );
    if (_entries.length >= _capacity) {
      // Кольцо: вытесняем пачкой по 10% — реже пересборка списка.
      final cut = (_capacity / 10).round();
      _entries.removeRange(0, cut.clamp(1, _entries.length));
      _dropped += cut.clamp(1, _entries.length);
    }
    _entries.add(entry);
    _persist(entry);
    _notifyCoalesced();
  }

  void debug(LogCategory c, String m, [Object? d]) =>
      log(LogLevel.debug, c, m, d);
  void info(LogCategory c, String m, [Object? d]) =>
      log(LogLevel.info, c, m, d);
  void warn(LogCategory c, String m, [Object? d]) =>
      log(LogLevel.warning, c, m, d);
  void error(LogCategory c, String m, [Object? d]) =>
      log(LogLevel.error, c, m, d);

  /// Очистка журнала (память и файл) — действие пользователя на экране.
  Future<void> clear() async {
    _entries.clear();
    _dropped = 0;
    _pendingLines.clear();
    final file = _file;
    if (file != null) {
      try {
        await file.writeAsString('', flush: true);
        _fileOk = true;
      } catch (_) {
        _fileOk = false;
      }
    }
    notifyListeners();
  }

  /// Полный текст журнала для копирования/экспорта.
  String exportText() {
    final now = DateTime.now();
    final buf = StringBuffer();
    buf.writeln('Dazed log — ${now.toIso8601String()}');
    if (appVersion != null && appVersion!.isNotEmpty) {
      buf.writeln('version: $appVersion');
    }
    buf.writeln(
      'entries: ${_entries.length}'
      ' (capacity $_capacity, oldest dropped: $_dropped)',
    );
    if (!_fileOk) buf.writeln('file log: unavailable');
    buf.writeln();
    for (final e in _entries) {
      buf.writeln(e.formatFull());
    }
    return buf.toString();
  }

  /// Записи, прошедшие фильтры экрана.
  List<LogEntry> where({
    Set<LogLevel>? levels,
    Set<LogCategory>? categories,
    String? query,
  }) {
    final q = query?.trim().toLowerCase();
    return _entries.where((e) {
      if (levels != null && levels.isNotEmpty && !levels.contains(e.level)) {
        return false;
      }
      if (categories != null &&
          categories.isNotEmpty &&
          !categories.contains(e.category)) {
        return false;
      }
      if (q != null && q.isNotEmpty) {
        final hay = '${e.message} ${e.detail ?? ''}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  void dispose() {
    // Последняя запись сбрасывается на диск немедленно (закрытие приложения).
    flush();
    super.dispose();
  }

  // --- персистентность ---------------------------------------------------

  void _persist(LogEntry entry) {
    final file = _file;
    if (file == null) return;
    _pendingLines.add(jsonEncode(entry.toJson()));
    if (!_flushScheduled) {
      _flushScheduled = true;
      // Дебаунс: пачка записей одного кадра уходит одним файловым вызовом.
      _flushTimer = Timer(const Duration(milliseconds: 700), flush);
    }
  }

  /// Немедленный сброс буфера на диск (закрытие приложения, тесты).
  void flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _flushScheduled = false;
    _flushNow();
  }

  Timer? _flushTimer;

  void _flushNow() {
    _flushScheduled = false;
    final file = _file;
    if (file == null || _pendingLines.isEmpty) return;
    final lines = List.of(_pendingLines);
    _pendingLines.clear();
    try {
      // Ротация: при превышении лимита оставляем свежую половину строк
      // (BUG-011: прежде файл читался дважды за один flush).
      if (file.existsSync() && file.lengthSync() > _fileMaxBytes) {
        final existing = _readLines(file);
        final kept = existing.skip(existing.length ~/ 2);
        file.writeAsStringSync('${kept.join('\n')}\n', flush: true);
      }
      file.writeAsStringSync(
        '${lines.join('\n')}\n',
        mode: FileMode.append,
        flush: true,
      );
      _fileOk = true;
    } catch (_) {
      // Журнал не должен ронять приложение: диск может быть недоступен.
      _fileOk = false;
    }
  }

  List<String> _readLines(File file) {
    try {
      return file
          .readAsStringSync()
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Загрузка хвоста файла в буфер при старте (лог переживает перезапуск).
  void _loadTail() {
    final file = _file;
    if (file == null || !file.existsSync()) return;
    try {
      final lines = _readLines(file);
      final parsed = <LogEntry>[];
      for (final line in lines) {
        try {
          parsed.add(
            LogEntry.fromJson(jsonDecode(line) as Map<String, dynamic>),
          );
        } catch (_) {
          // Битая строка (обрыв записи) — пропускаем.
        }
      }
      if (parsed.length > _capacity) {
        _dropped += parsed.length - _capacity;
        parsed.removeRange(0, parsed.length - _capacity);
      }
      _entries.addAll(parsed);
      if (_entries.isNotEmpty) {
        _nextSeq = _entries.last.seq + 1;
      }
      _fileOk = true;
    } catch (_) {
      _fileOk = false;
    }
  }

  // --- уведомления --------------------------------------------------------

  bool _notifyScheduled = false;

  /// Коалесцирование уведомлений: пачка записей в кадре — один rebuild.
  void _notifyCoalesced() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      notifyListeners();
    });
  }
}

/// Наблюдатель навигации: каждый переход экрана попадает в журнал.
class LogNavigatorObserver extends NavigatorObserver {
  LogNavigatorObserver({LogService? service})
    : service = service ?? LogService.I;

  final LogService service;

  void _log(String action, Route<dynamic>? route) {
    final name = route?.settings.name ?? route?.runtimeType.toString();
    service.debug(LogCategory.navigation, '$action → $name');
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _log('push', route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _log('pop', route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _log('replace', newRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _log('remove', route);
}
