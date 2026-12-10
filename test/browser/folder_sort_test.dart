import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/text/natural_compare.dart';
import 'package:dazed/core/text/search_normalizer.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/contract/folder_pagination.dart';

/// Фидбек 2026-12-10 (п.2): расширенная сортировка — natural («Серия 2»
/// раньше «Серия 10») и type (папки, видео, фото, аудио, прочее).

CloudItem item(
  String name, {
  bool isFolder = false,
  String? mimeType,
  int? size,
  DateTime? modified,
}) => CloudItem(
  name: name,
  isFolder: isFolder,
  identity: 'id/$name',
  mimeType: mimeType,
  size: size,
  modified: modified,
);

List<String> sorted(List<CloudItem> items, FolderSort sort) {
  final copy = [...items]..sort(FolderMerger.comparator(sort));
  return copy.map((i) => i.name).toList();
}

void main() {
  group('compareNaturalNames', () {
    test('числа сравниваются как числа, а не как строки', () {
      expect(compareNaturalNames('Серия 2', 'Серия 10'), isNegative);
      expect(compareNaturalNames('Серия 10', 'Серия 2'), isPositive);
      expect(compareNaturalNames('Серия 2', 'Серия 2'), isZero);
    });

    test('ведущие нули: значение первично, короткая запись раньше', () {
      expect(compareNaturalNames('track 02', 'track 10'), isNegative);
      expect(compareNaturalNames('track 2', 'track 02'), isNegative);
    });

    test('регистр и «ё/е» не влияют (R-21)', () {
      expect(compareNaturalNames('Ёлка', 'Елка'), isZero);
      expect(compareNaturalNames('ЕРШ', 'ёрш'), isZero);
    });

    test('пустые и разной длины строки', () {
      expect(compareNaturalNames('', ''), isZero);
      expect(compareNaturalNames('', 'a'), isNegative);
      expect(compareNaturalNames('ab', 'a'), isPositive);
    });

    test('цифры против букв — детерминированный порядок', () {
      final r = compareNaturalNames('1 часть', 'Глава');
      expect(r, isNonZero);
      expect(compareNaturalNames('Глава', '1 часть'), -r);
    });
  });

  group('FolderMerger.comparator: natural', () {
    test('эпизоды идут в числовом порядке', () {
      final items = [
        item('Серия 10.mkv'),
        item('Серия 2.mkv'),
        item('Серия 1.mkv'),
      ];
      expect(
        sorted(
          items,
          const FolderSort(
            FolderSortField.natural,
            FolderSortDirection.ascending,
          ),
        ),
        ['Серия 1.mkv', 'Серия 2.mkv', 'Серия 10.mkv'],
      );
    });

    test('папки впереди независимо от направления', () {
      final items = [
        item('b.mkv'),
        item('Папка', isFolder: true),
        item('a.mkv'),
      ];
      expect(
        sorted(
          items,
          const FolderSort(
            FolderSortField.natural,
            FolderSortDirection.descending,
          ),
        ),
        ['Папка', 'b.mkv', 'a.mkv'],
      );
    });
  });

  group('FolderMerger.comparator: type', () {
    test('папки, затем видео, фото, аудио, прочее', () {
      final items = [
        item('readme.txt'),
        item('song.mp3'),
        item('clip.mp4', mimeType: 'video/mp4'),
        item('Подпапка', isFolder: true),
        item('photo.jpg'),
      ];
      expect(
        sorted(
          items,
          const FolderSort(FolderSortField.type, FolderSortDirection.ascending),
        ),
        ['Подпапка', 'clip.mp4', 'photo.jpg', 'song.mp3', 'readme.txt'],
      );
    });

    test('тип определяется по расширению без mime', () {
      final items = [item('movie.mkv'), item('note.pdf'), item('pic.png')];
      expect(
        sorted(
          items,
          const FolderSort(FolderSortField.type, FolderSortDirection.ascending),
        ),
        ['movie.mkv', 'pic.png', 'note.pdf'],
      );
    });

    test('внутри группы — по имени, направление меняет порядок', () {
      final items = [item('b.mp4'), item('a.mp4')];
      const asc = FolderSort(
        FolderSortField.type,
        FolderSortDirection.ascending,
      );
      const desc = FolderSort(
        FolderSortField.type,
        FolderSortDirection.descending,
      );
      expect(sorted(items, asc), ['a.mp4', 'b.mp4']);
      expect(sorted(items, desc), ['b.mp4', 'a.mp4']);
    });
  });

  group('FolderMerger.comparator: прежние поля не сломаны', () {
    test('имя: регистронезависимо, папки впереди', () {
      final items = [
        item('Бета'),
        item('альфа'),
        item('Папка', isFolder: true),
      ];
      expect(
        sorted(
          items,
          const FolderSort(FolderSortField.name, FolderSortDirection.ascending),
        ),
        ['Папка', 'альфа', 'Бета'],
      );
    });

    test('дата и размер: отсутствующее значение — минимальное', () {
      final items = [
        item('no-date'),
        item('old', modified: DateTime(2026, 1, 1)),
        item('new', modified: DateTime(2026, 6, 1)),
      ];
      expect(
        sorted(
          items,
          const FolderSort(FolderSortField.date, FolderSortDirection.ascending),
        ),
        ['no-date', 'old', 'new'],
      );

      final sized = [
        item('small', size: 1),
        item('big', size: 9),
        item('none'),
      ];
      expect(
        sorted(
          sized,
          const FolderSort(
            FolderSortField.size,
            FolderSortDirection.descending,
          ),
        ),
        ['big', 'small', 'none'],
      );
    });
  });

  test('normalizeForSearch стабилен для natural-сравнения', () {
    expect(normalizeForSearch('Ё'), normalizeForSearch('е'));
  });
}
