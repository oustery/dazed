import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/contract/folder_pagination.dart';

/// R-08 (итерация «Качество кода»): сборка страниц и слияние — общий
/// алгоритм контрактного слоя для обоих движков.
CloudItem item(
  String identity, {
  String? name,
  bool isFolder = false,
  int? size,
  DateTime? modified,
}) => CloudItem(
  name: name ?? identity,
  isFolder: isFolder,
  identity: identity,
  size: size,
  modified: modified,
);

void main() {
  group('FolderPaginator.build (арифметика пагинации)', () {
    test('total известен: hasMore по сравнению с total', () {
      final page = FolderPaginator.build(
        items: [item('a'), item('b')],
        offset: 0,
        limit: 2,
        total: 5,
      );
      expect(page.nextOffset, 2);
      expect(page.hasMore, isTrue);
      expect(page.total, 5);
    });

    test('total известен и достигнут: hasMore false', () {
      final page = FolderPaginator.build(
        items: [item('a')],
        offset: 4,
        limit: 50,
        total: 5,
      );
      expect(page.nextOffset, 5);
      expect(page.hasMore, isFalse);
    });

    test('total неизвестен (Mail.ru): hasMore по полноте страницы', () {
      final full = FolderPaginator.build(
        items: [item('a'), item('b')],
        offset: 0,
        limit: 2,
      );
      expect(full.hasMore, isTrue);
      expect(full.total, isNull);

      final partial = FolderPaginator.build(
        items: [item('a')],
        offset: 0,
        limit: 50,
      );
      expect(partial.hasMore, isFalse);
    });

    test('пустая страница без total: конец папки', () {
      final page = FolderPaginator.build(
        items: const [],
        offset: 100,
        limit: 50,
      );
      expect(page.hasMore, isFalse);
      expect(page.nextOffset, 100);
    });
  });

  group('FolderMerger.merge (слияние страниц)', () {
    test('серверная сортировка: склейка без пересортировки', () {
      final merged = FolderMerger.merge(
        existing: [item('b'), item('a')],
        fresh: [item('c')],
        sort: const FolderSort(
          FolderSortField.name,
          FolderSortDirection.ascending,
        ),
        serverSorted: true,
      );
      expect(merged.map((i) => i.identity), ['b', 'a', 'c']);
    });

    test('клиентская сортировка: по имени, папки впереди', () {
      final merged = FolderMerger.merge(
        existing: [item('b')],
        fresh: [item('folder', isFolder: true), item('a')],
        sort: const FolderSort(
          FolderSortField.name,
          FolderSortDirection.ascending,
        ),
        serverSorted: false,
      );
      expect(merged.map((i) => i.identity), ['folder', 'a', 'b']);
    });

    test('дубли по identity выбрасываются (стык страниц и кеш)', () {
      final merged = FolderMerger.merge(
        existing: [item('a'), item('b')],
        fresh: [item('b'), item('c')],
        sort: const FolderSort(
          FolderSortField.name,
          FolderSortDirection.ascending,
        ),
        serverSorted: true,
      );
      expect(merged.map((i) => i.identity), ['a', 'b', 'c']);
    });

    test('сортировка по дате: отсутствующая дата считается минимальной', () {
      final newer = item(
        'new',
        modified: DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
      );
      final older = item(
        'old',
        modified: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
      );
      final undated = item('none');
      final merged = FolderMerger.merge(
        existing: [older, undated],
        fresh: [newer],
        sort: const FolderSort(
          FolderSortField.date,
          FolderSortDirection.descending,
        ),
        serverSorted: false,
      );
      expect(merged.map((i) => i.identity), ['new', 'old', 'none']);
    });

    test('сортировка по размеру, убывание', () {
      final merged = FolderMerger.merge(
        existing: const [],
        fresh: [item('s1', size: 10), item('s2', size: 30), item('s3')],
        sort: const FolderSort(
          FolderSortField.size,
          FolderSortDirection.descending,
        ),
        serverSorted: false,
      );
      expect(merged.map((i) => i.identity), ['s2', 's1', 's3']);
    });

    test('«ё» и регистр не влияют на порядок имён (R-21)', () {
      final merged = FolderMerger.merge(
        existing: const [],
        fresh: [item('Ёлка'), item('Ель'), item('ёжик'), item('жаба')],
        sort: const FolderSort(
          FolderSortField.name,
          FolderSortDirection.ascending,
        ),
        serverSorted: false,
      );
      // ё нормализуется в е: ёжик → «ежик», Ёлка → «елка», Ель → «ель».
      expect(merged.map((i) => i.identity), ['ёжик', 'Ёлка', 'Ель', 'жаба']);
    });
  });
}
