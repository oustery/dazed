import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/text/search_normalizer.dart';

/// R-21 (итерация «Качество кода»): нормализация поиска — регистр,
/// «ё/е», латинские диакритические буквы.
void main() {
  group('normalizeForSearch', () {
    test('регистр не важен', () {
      expect(normalizeForSearch('Теремок'), normalizeForSearch('теремок'));
    });

    test('ё нормализуется в е в обе стороны', () {
      expect(normalizeForSearch('Ёлка'), normalizeForSearch('Елка'));
      expect(normalizeForSearch('ёжик'), normalizeForSearch('ежик'));
      expect(normalizeForSearch('ЕЩЁ'), normalizeForSearch('еще'));
    });

    test('латинские диакритические буквы → базовые', () {
      expect(normalizeForSearch('Café'), normalizeForSearch('cafe'));
      expect(normalizeForSearch('Ünïcode'), normalizeForSearch('unicode'));
      expect(normalizeForSearch('naïve'), normalizeForSearch('naive'));
      expect(normalizeForSearch('Förder'), normalizeForSearch('forder'));
    });

    test('обычные строки не искажаются', () {
      expect(normalizeForSearch('iphone 16'), 'iphone 16');
      expect(normalizeForSearch('2026'), '2026');
      expect(normalizeForSearch(''), '');
    });
  });

  group('matchesSearchQuery', () {
    test('запрос находит без учёта регистра и ё/е', () {
      expect(matchesSearchQuery('Щёлкино лето', 'щёлкино'), isTrue);
      // ё→е: поиск «елка» находит «Ёлка» (щ и ш — разные буквы, не путать).
      expect(matchesSearchQuery('Тихая Ёлка', 'елка'), isTrue);
      expect(matchesSearchQuery('Ещё одно утро', 'еще одно'), isTrue);
      expect(matchesSearchQuery('ТЕРЕМОК', 'теремок'), isTrue);
    });

    test('диакритика не мешает поиску', () {
      expect(matchesSearchQuery('Café de la Paix', 'cafe de la'), isTrue);
      expect(matchesSearchQuery('Für Elise', 'fur elise'), isTrue);
    });

    test('пустой запрос — всё совпадает', () {
      expect(matchesSearchQuery('любая строка', ''), isTrue);
      expect(matchesSearchQuery('', ''), isTrue);
    });

    test('непохожая строка не совпадает', () {
      expect(matchesSearchQuery('Отчёт 2026', 'отчеты'), isFalse);
    });
  });
}
