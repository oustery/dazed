import 'package:flutter/material.dart';

import 'tokens.dart';

/// Темы «Quiet Orbit»: строгий Material 3, графитовые поверхности и мягкое
/// индиго-свечение. Контент важнее фона.
ThemeData buildLightTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Ds.seed);
  return _base(scheme, Ds.lightSurfaceContainer);
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Ds.seed,
    brightness: Brightness.dark,
    surface: Ds.darkSurface,
  );
  return _base(scheme, Ds.darkSurfaceContainer);
}

ThemeData _base(ColorScheme scheme, Color surfaceContainer) {
  final radius = BorderRadius.circular(Ds.r16);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme.copyWith(
      surfaceContainerLowest: scheme.surfaceContainerLowest,
    ),
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: surfaceContainer,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius),
      margin: const EdgeInsets.symmetric(horizontal: Ds.s16, vertical: Ds.s4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(Ds.minTouchTarget, Ds.minTouchTarget),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ds.r12),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(Ds.minTouchTarget, Ds.minTouchTarget),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ds.r12),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(Ds.minTouchTarget, Ds.minTouchTarget),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceContainer,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ds.r12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Ds.s16,
        vertical: Ds.s12,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: Ds.s16),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.secondaryContainer,
      labelType: NavigationRailLabelType.all,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ds.r12),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.5),
      thickness: 1,
      space: 1,
    ),
    visualDensity: VisualDensity.standard,
  );
}
