import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/features/browser/data/folder_cache.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';

/// R-10 (итерация «Надёжность»): персистентный кеш страниц папок —
/// возврат на экран не повторяет сетевой обход, офлайн-просмотр открытых
/// папок работает, «Обновить» пропускает кеш единожды.
CloudItem item(String name, {bool isFolder = false}) => CloudItem(
  name: name,
  isFolder: isFolder,
  identity: 'id-$name',
  size: isFolder ? null : 100,
);

FolderCacheEntry entry(
  List<CloudItem> items, {
  int nextOffset = 50,
  bool hasMore = true,
  DateTime? cachedAt,
}) => FolderCacheEntry(
  items: items,
  nextOffset: nextOffset,
  hasMore: hasMore,
  total: 100,
  cachedAt: cachedAt ?? DateTime.now(),
);

Future<FolderCache> cacheIn(
  Directory dir, {
  Duration? ttl,
  int maxEntries = 40,
}) async => FolderCache(
  file: File('${dir.path}/folder_cache'),
  ttl: ttl ?? FolderCache.defaultTtl,
  maxEntries: maxEntries,
);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dazed_cache_test');
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('запись и чтение страницы', () async {
    final cache = await cacheIn(tempDir);
    final key = cache.keyFor(
      sourceId: 'src1',
      identity: null,
      offset: 0,
      sort: const FolderSort(
        FolderSortField.name,
        FolderSortDirection.ascending,
      ),
    );
    await cache.put(key, entry([item('a'), item('b', isFolder: true)]));

    final loaded = await cache.get(key);
    expect(loaded, isNotNull);
    expect(loaded!.items.map((i) => i.name), ['a', 'b']);
    expect(loaded.items[1].isFolder, isTrue);
    expect(loaded.nextOffset, 50);
    expect(loaded.hasMore, isTrue);
    expect(loaded.total, 100);
  });

  test('ключ различает папку, смещение и сортировку', () async {
    final cache = await cacheIn(tempDir);
    String key(String? identity, int offset, FolderSortField field) =>
        cache.keyFor(
          sourceId: 'src1',
          identity: identity,
          offset: offset,
          sort: FolderSort(field, FolderSortDirection.ascending),
        );
    expect(
      key(null, 0, FolderSortField.name),
      isNot(key('sub', 0, FolderSortField.name)),
    );
    expect(
      key(null, 0, FolderSortField.name),
      isNot(key(null, 50, FolderSortField.name)),
    );
    expect(
      key(null, 0, FolderSortField.name),
      isNot(key(null, 0, FolderSortField.date)),
    );
    // Направление тоже входит в ключ (серверная сортировка).
    final dir1 = cache.keyFor(
      sourceId: 'src1',
      identity: null,
      offset: 0,
      sort: const FolderSort(
        FolderSortField.name,
        FolderSortDirection.ascending,
      ),
    );
    final dir2 = cache.keyFor(
      sourceId: 'src1',
      identity: null,
      offset: 0,
      sort: const FolderSort(
        FolderSortField.name,
        FolderSortDirection.descending,
      ),
    );
    expect(dir1, isNot(dir2));
  });

  test(
    'устаревшая запись не отдаётся через get, но видна через getStale',
    () async {
      final cache = await cacheIn(tempDir, ttl: Duration.zero);
      final key = cache.keyFor(
        sourceId: 'src1',
        identity: null,
        offset: 0,
        sort: const FolderSort(
          FolderSortField.name,
          FolderSortDirection.ascending,
        ),
      );
      await cache.put(key, entry([item('a')]));
      expect(await cache.get(key), isNull);
      expect(await cache.getStale(key), isNotNull);
    },
  );

  test('кеш переживает пересоздание объекта (персистентность)', () async {
    final cache1 = await cacheIn(tempDir);
    final key = cache1.keyFor(
      sourceId: 'src1',
      identity: null,
      offset: 0,
      sort: const FolderSort(
        FolderSortField.name,
        FolderSortDirection.ascending,
      ),
    );
    await cache1.put(key, entry([item('kept')]));
    expect(await File('${tempDir.path}/folder_cache.json').exists(), isTrue);

    final cache2 = await cacheIn(tempDir);
    final loaded = await cache2.get(key);
    expect(loaded, isNotNull);
    expect(loaded!.items.single.name, 'kept');
  });

  test('повреждённый файл кеша не ломает работу (пустой кеш)', () async {
    final cache = await cacheIn(tempDir);
    final file = File('${tempDir.path}/folder_cache.json');
    await file.writeAsString('{broken json');
    final key = cache.keyFor(
      sourceId: 'src1',
      identity: null,
      offset: 0,
      sort: const FolderSort(
        FolderSortField.name,
        FolderSortDirection.ascending,
      ),
    );
    expect(await cache.get(key), isNull);
    // И после записи файл снова читаем.
    await cache.put(key, entry([item('ok')]));
    final decoded =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect(decoded.containsKey(key), isTrue);
  });

  test('превышение maxEntries вытесняет самую старую запись', () async {
    final cache = await cacheIn(tempDir, maxEntries: 2);
    FolderSort sortOf(FolderSortField f) =>
        FolderSort(f, FolderSortDirection.ascending);
    final k1 = cache.keyFor(
      sourceId: 's',
      identity: null,
      offset: 0,
      sort: sortOf(FolderSortField.name),
    );
    final k2 = cache.keyFor(
      sourceId: 's',
      identity: null,
      offset: 50,
      sort: sortOf(FolderSortField.name),
    );
    final k3 = cache.keyFor(
      sourceId: 's',
      identity: null,
      offset: 100,
      sort: sortOf(FolderSortField.name),
    );
    final old = DateTime.now().subtract(const Duration(hours: 1));
    await cache.put(k1, entry([item('1')], cachedAt: old));
    await cache.put(k2, entry([item('2')]));
    // k1 — самая старая: k3 вытеснит её.
    await cache.put(k3, entry([item('3')]));
    expect(await cache.getStale(k1), isNull);
    expect(await cache.getStale(k2), isNotNull);
    expect(await cache.getStale(k3), isNotNull);
  });

  test('bypass помечается и потребляется однократно', bypassSemanticsTest);
}

/// Проверка семантики «пометил → потребил → второй раз уже пусто».
void bypassSemanticsTest() {
  expect(consumeFolderCacheBypass('src-x'), isFalse);
  markFolderCacheBypass('src-x');
  expect(consumeFolderCacheBypass('src-x'), isTrue);
  expect(consumeFolderCacheBypass('src-x'), isFalse);
}
