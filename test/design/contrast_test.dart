import 'dart:math' as math;

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/design_system/theme.dart';

/// R-06 (итерация «Продукт и совместимость»): автоматическая проверка
/// контраста ключевых пар цветов темы (WCAG 2.1). Прежде контраст не
/// проверялся нигде; теперь регрессия контраста роняет CI вместе с
/// остальными тестами.
///
/// Пороги: 4.5 — основной текст (AA), 3.0 — крупный/полужирный текст и
/// значки (AA Large). Пары Material 3 токенов семантически именно такие.
void main() {
  double luminance(Color c) {
    double channel(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * channel(c.r) +
        0.7152 * channel(c.g) +
        0.0722 * channel(c.b);
  }

  double ratio(Color a, Color b) {
    final la = luminance(a);
    final lb = luminance(b);
    final lighter = la > lb ? la : lb;
    final darker = la > lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  const bodyPairs = 4.5;
  const largePairs = 3.0;

  void check(ThemeData theme, List<(Color, Color, double, String)> pairs) {
    for (final (fg, bg, min, label) in pairs) {
      final r = ratio(fg, bg);
      expect(
        r,
        greaterThanOrEqualTo(min),
        reason: '$label: контраст ${r.toStringAsFixed(2)} < $min',
      );
    }
  }

  List<(Color, Color, double, String)> pairs(ColorScheme s) => [
    (s.onSurface, s.surface, bodyPairs, 'основной текст / фон'),
    (
      s.onSurfaceVariant,
      s.surfaceContainer,
      bodyPairs,
      'вторичный текст / контейнер',
    ),
    (s.onPrimary, s.primary, bodyPairs, 'текст на primary'),
    (
      s.onPrimaryContainer,
      s.primaryContainer,
      largePairs,
      'текст на primaryContainer',
    ),
    (
      s.onSecondaryContainer,
      s.secondaryContainer,
      largePairs,
      'текст на secondaryContainer (чипы)',
    ),
    (s.onError, s.error, bodyPairs, 'текст на error'),
    (
      s.onErrorContainer,
      s.errorContainer,
      largePairs,
      'текст на errorContainer (баннеры)',
    ),
    (
      s.onInverseSurface,
      s.inverseSurface,
      bodyPairs,
      'текст на inverseSurface (tooltip)',
    ),
    // Нeтекстовый контраст 3:1 (скилл pro-rules: Icon Contrast) —
    // значки-заглушки сетки превью на контейнере-подложке.
    (
      s.outline,
      s.surfaceContainerHighest,
      largePairs,
      'значки-заглушки / фон превью',
    ),
  ];

  test('Светлая тема: контраст основных пар не ниже AA', () {
    final theme = buildLightTheme();
    check(theme, pairs(theme.colorScheme));
  });

  test('Тёмная тема: контраст основных пар не ниже AA', () {
    final theme = buildDarkTheme();
    check(theme, pairs(theme.colorScheme));
  });
}
