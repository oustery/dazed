import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../providers/contract/cloud_provider.dart';

/// Запись кеша одной страницы папки (R-10, итерация «Надёжность»).
class FolderCacheEntry {
  const FolderCacheEntry({
    required this.items,
    required this.nextOffset,
    required this.hasMore,
    this.total,
    required this.cachedAt,
  });

  final List<CloudItem> items;
  final int nextOffset;
  final bool hasMore;
  final int? total;
  final DateTime cachedAt;

  Map<String, dynamic> toJson() => {
    'items': items.map((i) => i.toJson()).toList(),
    'nextOffset': nextOffset,
    'hasMore': hasMore,
    if (total != null) 'total': total,
    'cachedAt': cachedAt.toIso8601String(),
  };

  static FolderCacheEntry? fromJson(Map<String, dynamic> json) {
    try {
      final list = json['items'];
      if (list is! List) return null;
      final items = list
          .whereType<Map<String, dynamic>>()
          .map(CloudItem.fromJson)
          .toList(growable: false);
      return FolderCacheEntry(
        items: items,
        nextOffset: json['nextOffset'] as int? ?? 0,
        hasMore: json['hasMore'] as bool? ?? false,
        total: json['total'] as int?,
        cachedAt:
            DateTime.tryParse(json['cachedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
    } on FormatException {
      return null;
    }
  }
}

/// Персистентный кеш страниц папок (R-10, итерация «Надёжность»).
///
/// Зачем: кеш структуры папок жил только в памяти — возврат на экран
/// означал повторный сетевой обход, а офлайн-просмотр ранее открытых папок
/// был невозможен. Теперь страницы сохраняются на диск атомарной записью.
/// Свежие (в пределах [ttl]) отдаются сразу; устаревшие показываются
/// мгновенно и обновляются в фоне — stale-while-revalidate реализован в
/// [FolderController]. Объём ограничен: при превышении [maxEntries]
/// вытесняется самая старая запись.
class FolderCache {
  FolderCache({required File file, this.ttl = defaultTtl, this.maxEntries = 40})
    : file = File('${file.path}.json');

  static const Duration defaultTtl = Duration(minutes: 10);

  /// Файл кеша: `folder_cache` в каталоге поддержки приложения.
  final File file;
  final Duration ttl;
  final int maxEntries;

  Map<String, FolderCacheEntry>? _entries;

  /// Очередь записи (R-10): SWR, loadMore и «Обновить» могут вызывать put
  /// параллельно — атомарная запись через один .tmp гонится только из
  /// этой цепочки, иначе одновременные переименования взаимно сбивают друг
  /// друга (PathNotFound/FileSystemException).
  Future<void> _writeQueue = Future<void>.value();

  /// Ключ страницы: источник, папка, смещение и сортировка (серверная
  /// сортировка влияет на содержимое страницы — ключ обязан её учитывать).
  String keyFor({
    required String sourceId,
    required String? identity,
    required int offset,
    required FolderSort sort,
  }) =>
      '$sourceId|${identity ?? '<root>'}|$offset|${sort.field.name}|'
      '${sort.direction.name}';

  Future<Map<String, FolderCacheEntry>> _all() async {
    final cached = _entries;
    if (cached != null) return cached;
    final map = <String, FolderCacheEntry>{};
    if (await file.exists()) {
      try {
        final decoded =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        decoded.forEach((key, value) {
          if (value is Map<String, dynamic>) {
            final entry = FolderCacheEntry.fromJson(value);
            if (entry != null) map[key] = entry;
          }
        });
      } on FormatException {
        // Повреждённый файл (усечённая запись, сбой питания) — начинаем
        // с пустого кеша, сеть всегда вернёт свежие страницы.
      }
    }
    _entries = map;
    return map;
  }

  /// Свежая запись или null (отсутствует, повреждена, устарела).
  Future<FolderCacheEntry?> get(String key) async {
    final entry = (await _all())[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > ttl) return null;
    return entry;
  }

  /// Запись без проверки TTL — устаревшая страница полезна для
  /// мгновенного показа перед фоновым обновлением.
  Future<FolderCacheEntry?> getStale(String key) async => (await _all())[key];

  Future<void> put(String key, FolderCacheEntry entry) {
    // Каждый put встаёт в очередь: чтение-изменение-запись выполняются
    // последовательно. Сбой диска не роняет UI — кеш лишь оптимизация,
    // сеть всегда вернёт свежую страницу.
    final result = _writeQueue = _writeQueue.then((_) => _putNow(key, entry));
    return result;
  }

  Future<void> _putNow(String key, FolderCacheEntry entry) async {
    try {
      final map = await _all();
      map[key] = entry;
      while (map.length > maxEntries) {
        String? oldestKey;
        DateTime? oldest;
        map.forEach((k, v) {
          if (oldest == null || v.cachedAt.isBefore(oldest!)) {
            oldest = v.cachedAt;
            oldestKey = k;
          }
        });
        if (oldestKey == null) break;
        map.remove(oldestKey);
      }
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
        flush: true,
      );
      try {
        await tmp.rename(file.path);
      } on FileSystemException {
        await file.writeAsString(
          jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
          flush: true,
        );
        if (await tmp.exists()) await tmp.delete();
      }
    } on Exception {
      // Нет места / нет каталога / сбой питания — кеш пропускается,
      // приложение продолжает работать из сети.
    }
  }
}

/// Явное «Обновить» из меню: кеш единожды пропускается (потребляется при
/// следующей сборке контроллера), чтобы пользователь гарантированно увидел
/// сеть. Модульный набор переживает пересоздание нотифаера.
final Set<String> folderCacheBypassOnce = <String>{};

void markFolderCacheBypass(String sourceId) =>
    folderCacheBypassOnce.add(sourceId);

bool consumeFolderCacheBypass(String sourceId) =>
    folderCacheBypassOnce.remove(sourceId);
