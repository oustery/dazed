import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/features/browser/application/folder_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// v0.1.16 (волна 1 аудита): чистая логика мультивыбора файлов —
/// выбор, «выбрать все файлы», выход, пересечение с текущим списком.
void main() {
  CloudItem file(String identity, [String name = 'file']) => CloudItem(
    name: name,
    isFolder: false,
    identity: identity,
    canDownload: true,
    previewUrl: null,
  );

  CloudItem folder(String identity, [String name = 'folder']) => CloudItem(
    name: name,
    isFolder: true,
    identity: identity,
    canDownload: false,
    previewUrl: null,
  );

  test('пустой выбор — режим выключен', () {
    const selection = FolderSelection();
    expect(selection.isActive, isFalse);
    expect(selection.ids, isEmpty);
    expect(selection.clear().ids, isEmpty);
  });

  test('toggle добавляет и снимает выбор', () {
    const selection = FolderSelection();
    final one = selection.toggle('a');
    expect(one.isActive, isTrue);
    expect(one.ids, ['a']);
    final two = one.toggle('b');
    expect(two.ids, ['a', 'b']);
    final back = two.toggle('a');
    expect(back.ids, ['b']);
  });

  test('selectAllFiles: только файлы, папки не выбираются', () {
    final items = [file('f1'), folder('d1'), file('f2'), folder('d2')];
    final selection = const FolderSelection().selectAllFiles(items);
    expect(selection.ids, ['f1', 'f2']);
    expect(selection.isActive, isTrue);
  });

  test('downloadableFrom: выбор пересекается с текущим списком', () {
    final items = [file('f1'), file('f2'), file('f3'), folder('d1')];
    final selection = const FolderSelection(['f1', 'f3', 'd1', 'gone']);
    final downloadable = selection.downloadableFrom(items);
    // «gone» нет в списке, папка d1 не скачивается.
    expect(downloadable.map((i) => i.identity), ['f1', 'f3']);
  });

  test('exitSelection: clear возвращает в выключенный режим', () {
    final selection = const FolderSelection(['a', 'b']);
    final cleared = selection.clear();
    expect(cleared.isActive, isFalse);
    expect(cleared.toggle('a').ids, ['a']);
  });
}
