import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Шумовая текстура «иней» (фидбек 2026-12-10, п.8 — Frosted Noise Glass):
/// детерминированная alpha-маска 128×128, генерируется один раз в память
/// и рисуется через ImageShader с TileMode.repeated — нулевая стоимость
/// генерации на кадр и один слой внутри RepaintBoundary стекла.
class NoiseTexture {
  NoiseTexture._();

  static final NoiseTexture instance = NoiseTexture._();

  Future<ui.Image>? _image;

  /// Готовая текстура (кеш на процесс).
  Future<ui.Image> load() => _image ??= _build();

  /// LCG-генератор с фиксированным зерном: шум одинаков между запусками —
  /// «иней» не «кипит» при каждой перестройке панели.
  static Uint8List generate({int size = 128, double density = 0.42}) {
    final data = Uint8List(size * size * 4);
    var seed = 0x2F6E2B1;
    int nextInt() {
      seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      return seed;
    }

    for (var i = 0; i < size * size; i++) {
      final v = nextInt();
      final isSpeck = (v & 0xFF) < 255 * density;
      // Белые точки со случайной прозрачностью — на тёмном и светлом
      // фоне читаются одинаково; остальные пиксели прозрачны.
      final alpha = isSpeck ? (nextInt() & 0x3F) + 18 : 0;
      data[i * 4] = 255;
      data[i * 4 + 1] = 255;
      data[i * 4 + 2] = 255;
      data[i * 4 + 3] = alpha;
    }
    return data;
  }

  static Future<ui.Image> _build() => _buildRaw(generate());

  /// Декодирование сырой RGBA-маски через ImageDescriptor.raw.
  static Future<ui.Image> _buildRaw(Uint8List data) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: 128,
      height: 128,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }
}

/// Рисование шумовой маски поверх панели: тайлинг ImageShader покрывает
/// любые размеры без перегенерации текстуры.
class NoisePainter extends CustomPainter {
  const NoisePainter({required this.image, required this.opacity});

  final ui.Image image;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final paint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, opacity)
      ..filterQuality = FilterQuality.none
      ..shader = ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(NoisePainter oldDelegate) =>
      oldDelegate.opacity != opacity || oldDelegate.image != image;
}
