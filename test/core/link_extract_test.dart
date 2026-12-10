import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/text/link_extract.dart';

/// Фидбек 2026-12-10 (п.4): Regex-экстрактор ссылок из файла.

void main() {
  test('извлекает ссылки из списков и таблиц', () {
    const text = '''
Ссылки для проверки:
1) https://disk.yandex.ru/d/abc123
2) https://disk.yandex.ru/i/xyz, https://cloud.mail.ru/public/def/ghi
''';
    final links = extractLinks(text);
    expect(links.map((l) => l.url), [
      'https://disk.yandex.ru/d/abc123',
      'https://disk.yandex.ru/i/xyz',
      'https://cloud.mail.ru/public/def/ghi',
    ]);
  });

  test('снимает хвостовую пунктуацию и непарные скобки', () {
    const text = '''
(https://disk.yandex.ru/d/one), [https://cloud.mail.ru/public/two]
Строка с точкой в конце: https://disk.yandex.ru/d/three.
''';
    final urls = extractLinks(text).map((l) => l.url).toList();
    expect(urls, [
      'https://disk.yandex.ru/d/one',
      'https://cloud.mail.ru/public/two',
      'https://disk.yandex.ru/d/three',
    ]);
  });

  test('не снимает парную закрывающую скобку из адреса', () {
    const text =
        'см. https://ru.wikipedia.org/wiki/Путь_(информатика) — пример';
    final urls = extractLinks(text).map((l) => l.url).toList();
    expect(urls.first, 'https://ru.wikipedia.org/wiki/Путь_(информатика)');
  });

  test('дедупликация без учёта регистра схемы/хоста', () {
    const text = '''
https://disk.yandex.ru/d/same
HTTPS://DISK.YANDEX.RU/d/same
https://disk.yandex.ru/d/other
''';
    final urls = extractLinks(text).map((l) => l.url).toList();
    expect(urls, [
      'https://disk.yandex.ru/d/same',
      'https://disk.yandex.ru/d/other',
    ]);
  });

  test('номера строк — 1-based, для отчёта', () {
    const text = 'мусор\n\nhttps://cloud.mail.ru/public/a/b';
    final links = extractLinks(text);
    expect(links.single.line, 3);
  });

  test('лимит 5000 кандидатов уважается', () {
    final buffer = StringBuffer();
    for (var i = 0; i < 6000; i++) {
      buffer.writeln('https://disk.yandex.ru/d/item$i');
    }
    expect(extractLinks(buffer.toString()).length, maxExtractedLinks);
  });

  test('пустой и мусорный текст — пустой список', () {
    expect(extractLinks(''), isEmpty);
    expect(extractLinks('текст без ссылок\nftp://example.com/file'), isEmpty);
  });
}
