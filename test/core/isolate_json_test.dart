import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/core/util/isolate_json.dart';

void main() {
  test('маленький ответ разбирается на месте', () async {
    final result = await decodeJsonMap(
      '{"status":200,"body":{"type":"folder"}}',
    );
    expect(result['status'], 200);
  });

  test('большой ответ (>=64 КБ) разбирается вне основного изолята', () async {
    // Список из ~2000 элементов — заведомо больше порога 64 КБ.
    final item = jsonEncode({
      'type': 'file',
      'name': 'file-with-a-fairly-long-name-${'x' * 40}.tar.gz',
      'size': 3370,
      'mtime': 1788849976,
      'weblink': 'abc/def/item.tar.gz',
    });
    final big =
        '{"status":200,"body":{"type":"folder","list":['
        '${List.generate(2000, (_) => item).join(',')}]}}';
    expect(big.length, greaterThan(64 * 1024));

    final result = await decodeJsonMap(big);
    final body = result['body'] as Map<String, dynamic>;
    expect((body['list'] as List).length, 2000);
  });

  test('FormatException проходит насквозь для обеих веток', () async {
    await expectLater(
      decodeJsonMap('{not-json'),
      throwsA(isA<FormatException>()),
    );
    final big = '{broken:${'x' * 70000}';
    await expectLater(decodeJsonMap(big), throwsA(isA<FormatException>()));
  });

  test('BUG-010: порог по байтам UTF-8 — кириллица уходит в изолят', () async {
    // Ответ, у которого UTF-16-символов меньше 64 КБ, а UTF-8-байтов
    // больше: прежде проверка text.length отправляла его в разбор
    // в main-изоляте.
    final item = jsonEncode({
      'type': 'file',
      'name': 'Файл ${'ё' * 100}',
      'size': 3370,
      'mtime': 1788849976,
      'weblink': 'abc/def/item.tar.gz',
    });
    final big =
        '{"status":200,"body":{"type":"folder","list":['
        '${List.generate(250, (_) => item).join(',')}]}}';
    expect(big.length, lessThan(64 * 1024));
    expect(utf8.encode(big).length, greaterThan(64 * 1024));

    final result = await decodeJsonMap(big);
    final list = (result['body'] as Map<String, dynamic>)['list'] as List;
    expect(list.length, 250);
    expect((list.first as Map)['name'], contains('ё'));
  });
}
