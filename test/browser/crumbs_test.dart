import 'package:dazed/features/browser/application/folder_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 2 (аудит): длинный путь хлебных крошек схлопывается —
/// первый сегмент, разрыв «…», два последних. Чистая функция.
Breadcrumb crumb(String name) => Breadcrumb(name: name, identity: null);

void main() {
  test('короткий путь (≤4) не схлопывается', () {
    final crumbs = [crumb('root'), crumb('a'), crumb('b'), crumb('c')];
    final result = collapsedCrumbs(crumbs);
    expect(result.length, 4);
    expect(result.whereType<Breadcrumb>().length, 4);
    expect(result, everyElement(isNotNull));
  });

  test('длинный путь: первый, разрыв, два последних', () {
    final crumbs = [
      crumb('root'),
      crumb('a'),
      crumb('b'),
      crumb('c'),
      crumb('d'),
      crumb('last'),
    ];
    final result = collapsedCrumbs(crumbs);
    expect(result.length, 4);
    // null — разрыв «…» на втором месте. Breadcrumb без == — по имени.
    expect(result[0]!.name, 'root');
    expect(result[1], isNull);
    expect(result[2]!.name, 'd');
    expect(result[3]!.name, 'last');
  });

  test('ровно 5 сегментов тоже схлопывается', () {
    final crumbs = [crumb('r'), crumb('1'), crumb('2'), crumb('3'), crumb('x')];
    final result = collapsedCrumbs(crumbs);
    expect(result.length, 4);
    expect(result[0]!.name, 'r');
    expect(result[1], isNull);
    expect(result[2]!.name, '3');
    expect(result[3]!.name, 'x');
  });
}
