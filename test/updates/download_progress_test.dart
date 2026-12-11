import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/features/updates/application/download_progress.dart';

/// Фидбек 2026-12-11: подробный прогресс загрузки APK — троттлинг,
/// скорость по окну, ETA и форматирование времени.
void main() {
  group('DownloadProgressTracker', () {
    test('троттлинг: UI-снимок не чаще minInterval, сэмплы учитываются', () {
      var t = DateTime(2026, 12, 11, 15);
      final tracker = DownloadProgressTracker(
        minInterval: const Duration(milliseconds: 100),
        now: () => t,
      );
      expect(tracker.update(0, 1000), isNotNull); // первый — всегда
      t = t.add(const Duration(milliseconds: 30));
      expect(tracker.update(100, 1000), isNull); // подавлен троттлингом
      t = t.add(const Duration(milliseconds: 80));
      final next = tracker.update(200, 1000);
      expect(next, isNotNull);
      expect(next!.received, 200);
      // Досчитанная скорость: 200 Б за 110 мс ≈ 1818 Б/с (окно от нуля).
      expect(next.bytesPerSecond, closeTo(1818.1, 5));
    });

    test('скорость — по скользящему окну, а не по всему потоку', () {
      final base = DateTime(2026, 12, 11, 15);
      var t = base;
      final tracker = DownloadProgressTracker(
        window: const Duration(seconds: 3),
        minInterval: Duration.zero,
        now: () => t,
      );
      tracker.update(0, 100000);
      // Окно 3 с: сэмпл на 4-й секунде вытесняет старт — скорость
      // считается по последним трём секундам.
      t = base.add(const Duration(seconds: 1));
      tracker.update(1000, 100000);
      t = base.add(const Duration(seconds: 4));
      final p = tracker.update(4000, 100000)!;
      // В окне [1 с; 4 с]: (4000-1000) Б / 3 с = 1000 Б/с.
      expect(p.bytesPerSecond, closeTo(1000, 1));
    });

    test('fraction и percent: клэмпы и null без размера', () {
      const p = DownloadProgress(received: 250, total: 1000);
      expect(p.fraction, 0.25);
      expect(p.percent, 25);
      const noSize = DownloadProgress(received: 250, total: null);
      expect(noSize.fraction, isNull);
      expect(noSize.percent, isNull);
      const overflow = DownloadProgress(received: 2000, total: 1000);
      expect(overflow.fraction, 1.0);
    });

    test('eta считается при известном размере и положительной скорости', () {
      var t = DateTime(2026, 12, 11, 15);
      final tracker = DownloadProgressTracker(
        minInterval: Duration.zero,
        now: () => t,
      );
      tracker.update(0, 1000);
      t = t.add(const Duration(seconds: 1));
      final p = tracker.update(500, 1000)!;
      expect(p.bytesPerSecond, closeTo(500, 1));
      // Осталось 500 Б при 500 Б/с → ~1 с.
      expect(p.etaSeconds, closeTo(1, 0.1));
    });
  });

  group('formatEtaSeconds', () {
    const units = (sec: 'с', min: 'мин', hour: 'ч');

    test('секунды / минуты / часы без лишнего шума', () {
      expect(
        formatEtaSeconds(45, sec: units.sec, min: units.min, hour: units.hour),
        '45 с',
      );
      expect(
        formatEtaSeconds(120, sec: units.sec, min: units.min, hour: units.hour),
        '2 мин',
      );
      expect(
        formatEtaSeconds(
          7200,
          sec: units.sec,
          min: units.min,
          hour: units.hour,
        ),
        '2 ч',
      );
      expect(
        formatEtaSeconds(0, sec: units.sec, min: units.min, hour: units.hour),
        isEmpty,
      );
      expect(
        formatEtaSeconds(
          null,
          sec: units.sec,
          min: units.min,
          hour: units.hour,
        ),
        isEmpty,
      );
    });
  });
}
