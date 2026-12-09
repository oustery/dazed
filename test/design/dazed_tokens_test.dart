import 'package:dazed/design_system/dazed_tokens.dart';
import 'package:dazed/design_system/theme.dart';
import 'package:dazed/features/playback/presentation/video_player_screen.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 3 (аудит 5.10): токены Expressive — стекло/движение.
/// Токены живут в ThemeData и лерпятся.
void main() {
  group('DazedTokens в ThemeData', () {
    test('токены присутствуют в светлой и тёмной теме с значениями аудита', () {
      for (final theme in [buildLightTheme(), buildDarkTheme()]) {
        final tokens = theme.extension<DazedTokens>();
        expect(tokens, isNotNull);
        // Форма: стекло 24. FAB — стадион (MD3), без отдельного токена.
        expect(tokens!.shapeGlassRadius, 24);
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
      final b = a.copyWith(shapeGlassRadius: 40);
      expect(a.lerp(b, 0), a);
      expect(a.lerp(b, 1), b);
      expect(a.lerp(b, 0.5).shapeGlassRadius, 32); // (24 + 40) / 2
    });

    test('lerp движения лерпит длительности', () {
      final a = DazedTokens.fromScheme(buildLightTheme().colorScheme);
      final b = a.copyWith(motionMorph: const Duration(milliseconds: 400));
      expect(a.lerp(b, 0.5).motionMorph.inMilliseconds, 350);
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
