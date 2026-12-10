import 'dart:ui' show ImageFilter;

import 'package:dazed/design_system/dazed_tokens.dart';
import 'package:dazed/design_system/frosted_glass.dart';
import 'package:dazed/design_system/noise_texture.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 3 (аудит 5.10): Frosted Glass — blur 20 + tint surface 70% +
/// контур onSurface 10%; fallback доступности — сплошная surface.
void main() {
  const surface = Color(0xFF111318);
  const onSurface = Color(0xFFE3E2E6);
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF6878E8),
    brightness: Brightness.dark,
    surface: surface,
  ).copyWith(onSurface: onSurface);

  ThemeData theme() => ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [DazedTokens.fromScheme(scheme)],
  );

  Widget harness(Widget child, {bool highContrast = false}) => MaterialApp(
    theme: theme(),
    home: MediaQuery(
      data: MediaQueryData(highContrast: highContrast),
      child: Scaffold(
        body: Stack(
          // Фон под стеклом: blur размывает то, что нарисовано ниже.
          children: [
            Container(color: const Color(0xFF673AB7)),
            Center(key: const Key('panel'), child: child),
          ],
        ),
      ),
    ),
  );

  testWidgets('стекло: blur, tint surface 70%, контур 10%, радиус 24', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(const FrostedGlass(child: SizedBox(width: 120, height: 60))),
    );
    await tester.pump();

    // Blur активен (fallback не сработал).
    expect(find.byType(BackdropFilter), findsOneWidget);

    final decorated = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(const Key('panel')),
        matching: find.byType(DecoratedBox),
      ),
    );
    final box = decorated.decoration as BoxDecoration;
    expect(box.color, surface.withValues(alpha: 0.70));
    expect(box.borderRadius, BorderRadius.circular(24));
    expect((box.border as Border).top.color, onSurface.withValues(alpha: 0.10));
  });

  testWidgets('custom tintOpacity: sheet — tint 90% (аудит 6.9)', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const FrostedGlass(
          tintOpacity: 0.90,
          child: SizedBox(width: 120, height: 60),
        ),
      ),
    );
    await tester.pump();
    final decorated = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(const Key('panel')),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(
      (decorated.decoration as BoxDecoration).color,
      surface.withValues(alpha: 0.90),
    );
  });

  testWidgets('high-contrast: сплошная surface без blur (fallback)', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const FrostedGlass(child: SizedBox(width: 120, height: 60)),
        highContrast: true,
      ),
    );
    await tester.pump();

    // BackdropFilter исключён целиком — нулевая цена GPU.
    expect(find.byType(BackdropFilter), findsNothing);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byKey(const Key('panel')),
        matching: find.byType(Material),
      ),
    );
    expect(material.color, surface);
  });

  testWidgets('noise: текстура «иней» рисуется поверх tint (фидбек п.8)', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const FrostedGlass(noise: 0.3, child: SizedBox(width: 120, height: 60)),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await NoiseTexture.instance.load();
    });
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('panel')),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
      reason: 'шумовой слой появился после загрузки текстуры',
    );
  });

  testWidgets('noise: 0 — шумовой слой не строится вовсе', (tester) async {
    await tester.pumpWidget(
      harness(
        const FrostedGlass(noise: 0, child: SizedBox(width: 120, height: 60)),
      ),
    );
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const Key('panel')),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets('GlassSurface выключен: сплошная панель без blur (фидбек п.8)', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const GlassSurface(
          enabled: false,
          child: SizedBox(width: 120, height: 60),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byKey(const Key('panel')),
        matching: find.byType(Material),
      ),
    );
    expect(material.color, surface);
  });

  testWidgets('GlassSurface включен: FrostedGlass с пользовательским sigma', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const GlassSurface(
          enabled: true,
          sigma: 8,
          noise: 0.2,
          child: SizedBox(width: 120, height: 60),
        ),
      ),
    );
    await tester.pump();
    final filter = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
    final blur = filter.filter as ImageFilter;
    // sigma 8 применён к обеим осям (ImageFilter.blur хранит sigmaX/Y).
    expect(blur.toString(), contains('8'));
  });
}
