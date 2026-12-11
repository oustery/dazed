import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/design_system/customization.dart';
import 'package:dazed/design_system/noise_texture.dart';

/// Фидбек 2026-12-10 (п.7, п.8): варианты кастомизации и шумовая
/// текстура «иней».

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('UiFont: decode и fontFamily', () {
    expect(UiFontX.decode(null), UiFont.system);
    expect(UiFontX.decode('inter'), UiFont.inter);
    expect(UiFontX.decode('мусор'), UiFont.system);
    expect(UiFont.system.fontFamily, isNull);
    expect(UiFont.inter.fontFamily, 'Inter');
    expect(UiFont.manrope.fontFamily, 'Manrope');
    expect(UiFont.jetbrainsMono.fontFamily, 'JetBrains Mono');
  });

  test('AppIconVariant: decode и стабильные id', () {
    expect(AppIconVariantX.decode(null), AppIconVariant.dazed);
    expect(AppIconVariantX.decode('orbit'), AppIconVariant.orbit);
    expect(AppIconVariantX.decode('prism'), AppIconVariant.prism);
    // Прежние варианты (onyx/aurora/sunset) декодируются в стандарт —
    // их ресурсов больше нет, пользовательский выбор сбрасывается.
    expect(AppIconVariantX.decode('aurora'), AppIconVariant.dazed);
    expect(AppIconVariantX.decode('x'), AppIconVariant.dazed);
    for (final v in AppIconVariant.values) {
      expect(v.id, isNotEmpty);
      expect(v.backgroundHex, startsWith('#'));
      expect(v.foregroundHex, startsWith('#'));
    }
  });

  test('NoiseTexture.generate: детерминированная RGBA-маска 128×128', () {
    final a = NoiseTexture.generate();
    final b = NoiseTexture.generate();
    expect(a.length, 128 * 128 * 4);
    // Детерминированность: «иней» не меняется между запусками.
    expect(a, equals(b));

    // Формат: RGB белые, alpha — точечный (есть и прозрачные, и видимые).
    final alphas = <int>[];
    for (var i = 0; i < 128 * 128; i++) {
      expect(a[i * 4], 255);
      expect(a[i * 4 + 1], 255);
      expect(a[i * 4 + 2], 255);
      alphas.add(a[i * 4 + 3]);
    }
    expect(
      alphas.any((v) => v == 0),
      isTrue,
      reason: 'есть прозрачные пиксели',
    );
    expect(alphas.any((v) => v > 0), isTrue, reason: 'есть точки инея');
    final visible = alphas.where((v) => v > 0).length;
    expect(visible / alphas.length, inInclusiveRange(0.2, 0.6));
  });

  testWidgets('NoiseTexture.load декодирует текстуру в ui.Image', (
    tester,
  ) async {
    late final int width;
    late final int height;
    await tester.runAsync(() async {
      final image = await NoiseTexture.instance.load();
      width = image.width;
      height = image.height;
    });
    expect(width, 128);
    expect(height, 128);
  });
}
