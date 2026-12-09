import 'package:dazed/features/browser/presentation/folder_screen.dart';
import 'package:dazed/l10n/strings.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 3 (аудит 6.8): динамическая Semantics-метка FAB мультивыбора —
/// «Скачать выбранные файлы, 2 файла, 2,6 гигабайта». Чистая функция.
CloudItem file(String name, int? size) =>
    CloudItem(name: name, isFolder: false, identity: 'i-$name', size: size);

void main() {
  final en = Strings.resolve(AppLanguage.english);
  final ru = Strings.resolve(AppLanguage.russian);

  test('без известных размеров — метка без суммы', () {
    expect(
      selectedSemanticsLabel([file('a', null)], en),
      'Download selected files: 1',
    );
    expect(
      selectedSemanticsLabel([file('a', null)], ru),
      'Скачать выбранные файлы: 1',
    );
  });

  test('с суммой известных размеров — счётчик и размер', () {
    // 1000 + 2000 = 3000 Б = 2.9 KB.
    final label = selectedSemanticsLabel([
      file('a', 1000),
      file('b', 2000),
    ], en);
    expect(label, startsWith('Download selected files: 2'));
    expect(label, contains('KB'));
  });

  test('смешанный выбор: папки и неизвестные размеры не ломают сумму', () {
    final label = selectedSemanticsLabel([file('a', null), file('b', 512)], en);
    // 512 Б < 1024 — в байтах.
    expect(label, contains('512'));
    expect(label, contains('2'));
  });
}
