// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
import 'dart:ui' as ui show Image;
import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'dazed_tokens.dart';
import 'noise_texture.dart';

/// Frosted Glass (раздел 5.10 аудита, волна 3): blur 20 dp + tint surface
/// + контур 1 dp onSurface 10%. Токены — из [DazedTokens], хардкод
/// запрещён. Fallback доступности: при high-contrast — сплошная
/// surface без blur (сравнимая читаемость, нулевая цена GPU).
///
/// Один контейнер обслуживает шапку при скролле, оверлей плеера и
/// bottom sheet (tint 90% по правилу «blur дорог на слабых устройствах»).
class FrostedGlass extends StatelessWidget {
  const FrostedGlass({
    super.key,
    required this.child,
    this.radius,
    this.tintOpacity,
    this.blurSigma,
    this.noise = 0,
    this.padding,
    this.border = true,
  });

  final Widget child;

  /// Радиус ClipRRect; по умолчанию — [DazedTokens.shapeGlassRadius] (24).
  final double? radius;

  /// Непрозрачность tint поверх blur: панель плеера 70%, sheet 90%.
  final double? tintOpacity;

  /// Sigma blur; по умолчанию [DazedTokens.glassBlur] (20).
  final double? blurSigma;

  /// Фидбек п.8: плотность шумовой текстуры «иней» (0..0.6). 0 — шум
  /// не рисуется (стандартное стекло волны 3).
  final double noise;

  final EdgeInsetsGeometry? padding;

  /// Контур 1 dp onSurface 10% — граница стекла на однородном фоне.
  final bool border;

  @override
  Widget build(BuildContext context) {
    final tokens = DazedTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final glassRadius = BorderRadius.circular(
      radius ?? tokens.shapeGlassRadius,
    );
    final tint = tokens.glassTint.withValues(
      alpha: tintOpacity ?? tokens.glassTintOpacity,
    );
    final content = Padding(padding: padding ?? EdgeInsets.zero, child: child);
    final clampedNoise = noise.clamp(0.0, 0.6);

    // Доступность (раздел 5.10): high-contrast — сплошная поверхность,
    // blur и шум отключаются полностью. Контур усиливается outline-цветом,
    // чтобы граница панели читалась без стекла.
    if (MediaQuery.highContrastOf(context)) {
      return Material(
        color: tokens.glassTint,
        shape: RoundedRectangleBorder(
          borderRadius: glassRadius,
          side: BorderSide(color: scheme.outline, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    return ClipRRect(
      borderRadius: glassRadius,
      child: RepaintBoundary(
        // Стоимость blur ограничена одним слоем (раздел 5.10: blur дорог
        // на слабых устройствах — применяется только здесь). Шум (п.8)
        // — статичная тайловая текстура поверх tint: без генерации на кадр.
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: blurSigma ?? tokens.glassBlur,
            sigmaY: blurSigma ?? tokens.glassBlur,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tint,
              borderRadius: glassRadius,
              border: border ? Border.all(color: tokens.glassBorder) : null,
            ),
            // Шум (п.8) — под контентом, поверх tint: статичный тайл,
            // FutureBuilder ждёт однократное декодирование текстуры.
            child: Stack(
              children: [
                if (clampedNoise > 0)
                  Positioned.fill(
                    child: FutureBuilder<ui.Image>(
                      future: NoiseTexture.instance.load(),
                      builder: (context, snapshot) {
                        final image = snapshot.data;
                        if (image == null) return const SizedBox.shrink();
                        return CustomPaint(
                          painter: NoisePainter(
                            image: image,
                            opacity: clampedNoise,
                          ),
                        );
                      },
                    ),
                  ),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Точка применения темы «стекло» (фидбек п.8): включено — FrostedGlass
/// с параметрами пользователя, выключено — сплошная поверхность той же
/// геометрии (нулевая цена GPU). high-contrast обрабатывается внутри
/// FrostedGlass; здесь — только пользовательский переключатель.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.enabled,
    this.sigma,
    this.noise = 0,
    this.tintOpacity,
    this.radius,
    this.padding,
    this.border = true,
    required this.child,
  });

  final bool enabled;
  final double? sigma;
  final double noise;
  final double? tintOpacity;
  final double? radius;
  final EdgeInsetsGeometry? padding;
  final bool border;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      final tokens = DazedTokens.of(context);
      final scheme = Theme.of(context).colorScheme;
      final glassRadius = BorderRadius.circular(
        radius ?? tokens.shapeGlassRadius,
      );
      return ClipRRect(
        borderRadius: glassRadius,
        child: Material(
          color: tokens.glassTint,
          shape: RoundedRectangleBorder(
            borderRadius: glassRadius,
            side: BorderSide(color: scheme.outline.withValues(alpha: 0.4)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      );
    }
    return FrostedGlass(
      radius: radius,
      blurSigma: sigma,
      noise: noise,
      tintOpacity: tintOpacity,
      padding: padding,
      border: border,
      child: child,
    );
  }
}

/// Диалог в контейнере матового стекла (фидбек 2026-12-11: стекло
/// «повсеместно, где уместно»). Тайлинг — как у sheet: tint 90%.
/// При выключенном стекле [GlassSurface] даёт сплошную поверхность той
/// же геометрии; high-contrast обрабатывается внутри [FrostedGlass].
/// Параметры стекла (enabled/sigma/noise) вызывающий берёт из настроек.
Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool enabled = false,
  double sigma = 20,
  double noise = 0,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: GlassSurface(
        enabled: enabled,
        sigma: sigma,
        noise: noise,
        radius: 28,
        tintOpacity: 0.90,
        child: builder(dialogContext),
      ),
    ),
  );
}

/// Появление/скрытие стеклянных панелей (раздел 6.7: «пружина 200 мс,
/// fade + slide 16 dp»). Отдельный виджет, потому что BackdropFilter
/// нельзя прятать через Opacity(0) — нулевая прозрачность всё равно
/// исполняет blur: панель выводится из дерева целиком.
class GlassReveal extends StatefulWidget {
  const GlassReveal({
    super.key,
    required this.visible,
    required this.child,
    this.alignment = Alignment.bottomCenter,
  });

  final bool visible;
  final Widget child;

  /// Куда смещается панель при скрытии (шапка — вверх, контролы — вниз).
  final Alignment alignment;

  @override
  State<GlassReveal> createState() => _GlassRevealState();
}

class _GlassRevealState extends State<GlassReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController.unbounded(
    vsync: this,
    value: widget.visible ? 1 : 0,
  );

  @override
  void didUpdateWidget(GlassReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    final tokens = DazedTokens.of(context);
    _pop.animateSpring(
      tokens.spring,
      animationsEnabled: !MediaQuery.disableAnimationsOf(context),
      from: _pop.value,
      to: widget.visible ? 1 : 0,
    );
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pop,
      builder: (context, child) {
        final t = _pop.value.clamp(0.0, 1.0);
        if (t <= 0) return const SizedBox.shrink();
        return IgnorePointer(
          ignoring: t < 1,
          child: Opacity(
            opacity: t,
            child: Transform.translate(
              // Скрытие — на 16 dp в сторону [alignment].
              offset: Offset(
                0,
                (1 - t) * 16 * (widget.alignment.y < 0 ? -1 : 1),
              ),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
