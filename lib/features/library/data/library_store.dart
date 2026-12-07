import 'dart:convert';
import 'dart:io';

import '../domain/link_source.dart';

/// Локальное JSON-хранилище библиотеки (v1).
///
/// Решение по хранению: вместо Drift/SQLite из предварительного плана
/// выбран файл JSON — нулевые нативные зависимости, тривиальная миграция.
/// Файл маленький (десятки/сотни ссылок), запись атомарная (tmp + rename).
/// Переезд на Drift, если потребуется индекс и запросы, не затронет
/// интерфейсы контроллера.
class LibraryStore {
  LibraryStore({required Directory directory})
    : _file = File('${directory.path}${Platform.pathSeparator}library.json');

  final File _file;

  Future<List<LinkSource>> load() async {
    if (!await _file.exists()) return const [];
    try {
      final text = await _file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! List) return const [];
      // growable: true — контроллер сортирует список на месте; прежний
      // growable: false ронял build() с «Unsupported operation: Cannot
      // modify an unmodifiable list» (скриншот v0.1.4), а баннер при этом
      // выглядел как сетевая ошибка.
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(LinkSource.fromJson)
          .toList();
    } on FormatException {
      // Повреждённый файл не должен валить приложение: начинаем с пустой
      // библиотеки (пользовательские ссылки остаются в резервной копии ниже).
      try {
        await _file.copy('${_file.path}.corrupt.bak');
      } on IOException {
        // ignore
      }
      return const [];
    }
  }

  Future<void> save(List<LinkSource> sources) async {
    final json = jsonEncode(sources.map((s) => s.toJson()).toList());
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    try {
      await tmp.rename(_file.path);
    } on FileSystemException {
      // Некоторые файловые системы не поддерживают rename поверх существующего
      await _file.writeAsString(json, flush: true);
      await tmp.delete();
    }
  }

  /// R-24: JSON-конверт экспорта. Отдельный от «плоского» формата на диске:
  /// конверт самодостаточен (приложение, схема, дата) и безопасно
  /// расширяется, а парсер принимает и старый плоский список — файл,
  /// экспортированный раньше, импортируется без миграций.
  static String encodeExport(List<LinkSource> sources) =>
      jsonEncode(<String, dynamic>{
        'app': 'dazed',
        'schema': 1,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'sources': sources.map((s) => s.toJson()).toList(),
      });

  /// Разбор строки импорта: конверт R-24 или плоский список источников.
  /// Повреждённые записи пропускаются — частичное восстановление лучше
  /// отказа из-за одной битой строки. FormatException — файл не наша
  /// структура вовсе (пустой, HTML, чужой JSON).
  static List<LinkSource> decodeExport(String raw) {
    final decoded = jsonDecode(raw);
    final List<dynamic> list;
    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map<String, dynamic>) {
      if (decoded['app'] != null && decoded['app'] != 'dazed') {
        throw const FormatException('export-not-dazed');
      }
      final sources = decoded['sources'];
      if (sources is! List) throw const FormatException('sources-missing');
      list = sources;
    } else {
      throw const FormatException('export-shape');
    }
    final result = <LinkSource>[];
    for (final entry in list) {
      if (entry is! Map<String, dynamic>) continue;
      try {
        result.add(LinkSource.fromJson(entry));
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return result;
  }
}
