// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
import 'dart:ui' show lerpDouble;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Токены Material 3 Expressive «Dazed» (раздел 5.10 аудита, волна 3):
/// стекло (Frosted Glass) и движение (пружины).
///
/// Единый источник для MorphingFab и FrostedGlass: экраны берут значения
/// отсюда, а не литералами — хардкод запрещён аудитом. Движение: мелкие
/// переходы 150–300 мс, крупные до 500 мс, физика — пружины
/// (SpringSimulation). Fallback (раздел 5.10): при
/// [MediaQuery.highContrastOf] стекло заменяется сплошной поверхностью,
/// при [MediaQuery.disableAnimationsOf] переходы выполняются без
/// анимации (проверяется в виджетах — токен не знает о MediaQuery).
@immutable
class DazedTokens extends ThemeExtension<DazedTokens> {
  const DazedTokens({
    required this.shapeGlassRadius,
    required this.glassBlur,
    required this.glassTint,
    required this.glassTintOpacity,
    required this.glassBorder,
    required this.motionFast,
    required this.motionNormal,
    required this.motionMorph,
    required this.motionLarge,
    required this.springStiffness,
    required this.springDamping,
  });

  /// Построение из ColorScheme: цвет стекла — семантическая surface,
  /// контур — onSurface (задаётся непрозрачностью в [glassBorder]).
  factory DazedTokens.fromScheme(ColorScheme scheme) => DazedTokens(
    // Стекло: радиус 24 dp, blur 20, tint surface 70%, контур onSurface 10%.
    shapeGlassRadius: 24,
    glassBlur: 20,
    glassTint: scheme.surface,
    glassTintOpacity: 0.70,
    glassBorder: scheme.onSurface.withValues(alpha: 0.10),
    // Движение: мелкие 150–300 мс, крупные до 500 мс.
    motionFast: const Duration(milliseconds: 150),
    motionNormal: const Duration(milliseconds: 250),
    motionMorph: const Duration(milliseconds: 300),
    motionLarge: const Duration(milliseconds: 500),
    springStiffness: 170,
    springDamping: 16,
  );

  // ===== Формы =====
  final double shapeGlassRadius;

  // ===== Стекло =====
  final double glassBlur;
  final Color glassTint;
  final double glassTintOpacity;
  final Color glassBorder;

  // ===== Движение =====
  final Duration motionFast;
  final Duration motionNormal;
  final Duration motionMorph;
  final Duration motionLarge;
  final double springStiffness;
  final double springDamping;

  /// Физика по умолчанию (M3 Expressive): одна пружина для морфа,
  /// появления и скрытия — консистентный «отклик» интерфейса.
  SpringDescription get spring => SpringDescription(
    mass: 1,
    stiffness: springStiffness,
    damping: springDamping,
  );

  static DazedTokens of(BuildContext context) =>
      Theme.of(context).extension<DazedTokens>() ??
      DazedTokens.fromScheme(Theme.of(context).colorScheme);

  @override
  DazedTokens copyWith({
    double? shapeGlassRadius,
    double? glassBlur,
    Color? glassTint,
    double? glassTintOpacity,
    Color? glassBorder,
    Duration? motionFast,
    Duration? motionNormal,
    Duration? motionMorph,
    Duration? motionLarge,
    double? springStiffness,
    double? springDamping,
  }) => DazedTokens(
    shapeGlassRadius: shapeGlassRadius ?? this.shapeGlassRadius,
    glassBlur: glassBlur ?? this.glassBlur,
    glassTint: glassTint ?? this.glassTint,
    glassTintOpacity: glassTintOpacity ?? this.glassTintOpacity,
    glassBorder: glassBorder ?? this.glassBorder,
    motionFast: motionFast ?? this.motionFast,
    motionNormal: motionNormal ?? this.motionNormal,
    motionMorph: motionMorph ?? this.motionMorph,
    motionLarge: motionLarge ?? this.motionLarge,
    springStiffness: springStiffness ?? this.springStiffness,
    springDamping: springDamping ?? this.springDamping,
  );

  @override
  DazedTokens lerp(ThemeExtension<DazedTokens>? other, double t) {
    if (other is! DazedTokens) return this;
    return DazedTokens(
      shapeGlassRadius: lerpDouble(
        shapeGlassRadius,
        other.shapeGlassRadius,
        t,
      )!,
      glassBlur: lerpDouble(glassBlur, other.glassBlur, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassTintOpacity: lerpDouble(
        glassTintOpacity,
        other.glassTintOpacity,
        t,
      )!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      motionFast: _lerpDuration(motionFast, other.motionFast, t),
      motionNormal: _lerpDuration(motionNormal, other.motionNormal, t),
      motionMorph: _lerpDuration(motionMorph, other.motionMorph, t),
      motionLarge: _lerpDuration(motionLarge, other.motionLarge, t),
      springStiffness: lerpDouble(springStiffness, other.springStiffness, t)!,
      springDamping: lerpDouble(springDamping, other.springDamping, t)!,
    );
  }

  static Duration _lerpDuration(Duration a, Duration b, double t) => Duration(
    milliseconds: lerpDouble(a.inMilliseconds, b.inMilliseconds, t)!.round(),
  );

  @override
  int get hashCode => Object.hash(
    shapeGlassRadius,
    glassBlur,
    glassTint,
    glassTintOpacity,
    glassBorder,
    motionFast,
    motionNormal,
    motionMorph,
    motionLarge,
    springStiffness,
    springDamping,
  );

  @override
  bool operator ==(Object other) =>
      other is DazedTokens &&
      other.shapeGlassRadius == shapeGlassRadius &&
      other.glassBlur == glassBlur &&
      other.glassTint == glassTint &&
      other.glassTintOpacity == glassTintOpacity &&
      other.glassBorder == glassBorder &&
      other.motionFast == motionFast &&
      other.motionNormal == motionNormal &&
      other.motionMorph == motionMorph &&
      other.motionLarge == motionLarge &&
      other.springStiffness == springStiffness &&
      other.springDamping == springDamping;
}

/// Пружинный запуск анимации (раздел 5.10: «SpringSimulation через
/// Physics-обёртку»). Контроллер обязан быть unbounded: пружина
/// перелетает цель и возвращается — «живой» отклик M3 Expressive.
extension SpringAnimation on AnimationController {
  /// Пружина из [from] к [to]. При выключенных анимациях (a11y:
  /// disableAnimations) значение ставится сразу, без имитации.
  TickerFuture animateSpring(
    SpringDescription spring, {
    required bool animationsEnabled,
    double from = 0,
    double to = 1,
  }) {
    if (!animationsEnabled) {
      value = to;
      return TickerFuture.complete();
    }
    return animateWith(SpringSimulation(spring, from, to, 0));
  }
}
