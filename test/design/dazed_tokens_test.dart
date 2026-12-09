import 'package:dazed/design_system/dazed_tokens.dart';
import 'package:dazed/design_system/morphing_fab.dart';
import 'package:dazed/design_system/theme.dart';
import 'package:dazed/features/playback/presentation/video_player_screen.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 3 (аудит 5.10): токены Expressive — формы/стекло/движение.
/// Токены живут в ThemeData, лерпятся, squircle строится на Path.
void main() {
  group('DazedTokens в ThemeData', () {
    test('токены присутствуют в светлой и тёмной теме с значениями аудита', () {
      for (final theme in [buildLightTheme(), buildDarkTheme()]) {
        final tokens = theme.extension<DazedTokens>();
        expect(tokens, isNotNull);
        // Формы: squircle 20, pill 28, стекло 24.
        expect(tokens!.shapeSquircleRadius, 20);
        expect(tokens.shapePillRadius, 28);
        expect(tokens.shapeGlassRadius, 24);
        // Стекло: blur 20, tint surface 70%, контур onSurface 10%.
        expect(tokens.glassBlur, 20);
        expect(tokens.glassTintOpacity, moreOrLessEquals(0.70, epsilon: 1e-9));
        expect(tokens.glassTint, theme.colorScheme.surface);
        expect(
          tokens.glassBorder,
          theme.colorScheme.onSurface.withValues(alpha: 0.10),
        );
        // Движение: мелкие 150–300 мс, крупные до 500 мс.
        expect(tokens.motionFast.inMilliseconds, 150);
        expect(tokens.motionNormal.inMilliseconds, 250);
        expect(tokens.motionMorph.inMilliseconds, 300);
        expect(tokens.motionLarge.inMilliseconds, 500);
        // Физика — пружина (раздел 5.10).
        expect(tokens.spring.stiffness, 170);
        expect(tokens.spring.damping, 16);
      }
    });

    test('lerp: t=0 — текущие, t=1 — другие, середина — между', () {
      final a = DazedTokens.fromScheme(buildLightTheme().colorScheme);
      final b = a.copyWith(shapeSquircleRadius: 40);
      expect(a.lerp(b, 0), a);
      expect(a.lerp(b, 1), b);
      expect(a.lerp(b, 0.5).shapeSquircleRadius, 30); // (20 + 40) / 2
    });

    test('lerp движения лерпит длительности', () {
      final a = DazedTokens.fromScheme(buildLightTheme().colorScheme);
      final b = a.copyWith(motionMorph: const Duration(milliseconds: 400));
      expect(a.lerp(b, 0.5).motionMorph.inMilliseconds, 350);
    });
  });

  group('SquircleBorder', () {
    test('путь суперэллипса совпадает с прямоугольником по границам', () {
      const rect = Rect.fromLTWH(0, 0, 120, 56);
      final path = SquircleBorder.superellipsePath(rect);
      expect(path.getBounds(), rect);
    });

    test('диагональ ближе к углу, чем у круга (n = 4)', () {
      // Суперэллипс «жирнее» круга по диагонали: на 45° граница
      // squircle лежит на ~23.6 dp от центра, круг — на ~19.8 dp.
      // Точка center+(21,21) = (49,49): внутри squircle, снаружи круга.
      const rect = Rect.fromLTWH(0, 0, 56, 56);
      final squircle = SquircleBorder(radius: 28).getOuterPath(rect);
      final circle = Path()
        ..addOval(Rect.fromCenter(center: rect.center, width: 56, height: 56));
      const onDiagonal = Offset(49, 49);
      expect(squircle.contains(onDiagonal), isTrue);
      expect(circle.contains(onDiagonal), isFalse);
    });

    test('лерп формы 20 → 28 обслуживает морф squircle ↔ pill', () {
      const a = SquircleBorder(radius: 20);
      const b = SquircleBorder(radius: 28);
      final mid = a.lerpTo(b, 0.5) as SquircleBorder;
      expect(mid.radius, 24);
    });
  });

  group('morphFabWidth (аудит 6.8: minSize 56×56)', () {
    const style = TextStyle(fontSize: 14);

    test('без подписи — свёрнутый FAB 56', () {
      expect(morphFabWidth(null, style), 56);
      expect(morphFabWidth('', style), 56);
    });

    test('с подписью — шире 56 и растёт с длиной текста', () {
      final short = morphFabWidth('OK', style);
      final long = morphFabWidth('Добавить ссылку', style);
      expect(short, greaterThan(56));
      expect(long, greaterThan(short));
    });
  });

  group('плеер волны 3', () {
    const duration = Duration(minutes: 2);

    test('seekTarget: зажим ±10 с по границам файла', () {
      expect(
        seekTarget(const Duration(seconds: 5), duration, -10),
        Duration.zero,
      );
      expect(
        seekTarget(const Duration(minutes: 1, seconds: 55), duration, 10),
        duration,
      );
      expect(
        seekTarget(const Duration(seconds: 30), duration, 10),
        const Duration(seconds: 40),
      );
      expect(
        seekTarget(Duration.zero, duration, 10),
        const Duration(seconds: 10),
      );
    });

    test('playerSpeeds: диапазон 0.5–2× без повторов', () {
      expect(playerSpeeds.first, 0.5);
      expect(playerSpeeds.last, 2.0);
      expect(playerSpeeds, contains(1.0));
      expect(playerSpeeds.toSet().length, playerSpeeds.length);
    });
  });
}
