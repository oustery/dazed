import 'package:dazed/features/downloads/domain/download_task.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 2 (аудит): ETA — остаток времени по текущей скорости.
/// Чистая функция без Flutter — тестируется напрямую.
void main() {
  test('скорость нулевая или отрицательная — ETA недоступен', () {
    expect(etaSeconds(0, 1000, 0), isNull);
    expect(etaSeconds(0, 1000, -5), isNull);
    expect(etaSeconds(0, null, 100), isNull);
  });

  test('размер неизвестен — ETA недоступен', () {
    expect(etaSeconds(500, null, 100), isNull);
  });

  test('скачано больше или равно полного — ETA недоступен', () {
    expect(etaSeconds(1000, 1000, 100), isNull);
    expect(etaSeconds(1200, 1000, 100), isNull);
  });

  test('остаток делится на скорость: 900 байт при 100 Б/с — 9 с', () {
    expect(etaSeconds(100, 1000, 100), 9);
  });

  test('дробный остаток округляется вверх: 1 байт при 2 Б/с — 1 с', () {
    expect(etaSeconds(999, 1000, 2), 1);
  });
}
