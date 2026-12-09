// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'dazed_tokens.dart';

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

    // Доступность (раздел 5.10): high-contrast — сплошная поверхность,
    // blur отключается полностью. Контур усиливается outline-цветом,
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
        // на слабых устройствах — применяется только здесь).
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
            child: content,
          ),
        ),
      ),
    );
  }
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
