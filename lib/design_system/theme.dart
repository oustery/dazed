// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'dazed_tokens.dart';
import 'tokens.dart';

/// Темы «Quiet Orbit»: строгий Material 3, графитовые поверхности и мягкое
/// индиго-свечение. Контент важнее фона.
ThemeData buildLightTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Ds.seed);
  // Фирменный контейнерный ряд выведен в роли схемы — карточки, поля и
  // скелетоны красятся из токенов темы, а не хардкодом на экранах.
  final branded = scheme.copyWith(
    surfaceContainer: Ds.lightSurfaceContainer,
    surfaceContainerHigh: const Color(0xFFE8EAF2),
    surfaceContainerHighest: const Color(0xFFE0E2EC),
  );
  return _base(branded, branded.surfaceContainer);
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Ds.seed,
    brightness: Brightness.dark,
    surface: Ds.darkSurface,
  );
  // Графитовый ряд «Quiet Orbit»: #111318 → #3A3E47, контейнер — брендовый.
  final branded = scheme.copyWith(
    surfaceContainerLow: const Color(0xFF1A1C21),
    surfaceContainer: Ds.darkSurfaceContainer,
    surfaceContainerHigh: const Color(0xFF272A31),
    surfaceContainerHighest: const Color(0xFF33363F),
  );
  return _base(branded, branded.surfaceContainer);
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
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Ds.s16),
      // Скруглённая подсветка нажатия на ListTile внутри карточек.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ds.r12),
      ),
    ),
    dialogTheme: DialogThemeData(
      // M3: тон. поверхность контейнера выше фона, радиус 28.
      backgroundColor: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      // M3: FAB полностью скруглён — стадион (радиус = высота/2).
      // Прежнее 16 dp было наследием M2 и расходилось с MorphingFab.
      shape: const StadiumBorder(),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(Ds.r8),
      ),
      textStyle: _tooltipTextStyle(scheme),
      waitDuration: const Duration(milliseconds: 450),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.secondaryContainer,
      labelType: NavigationRailLabelType.all,
    ),
    // Переходы: predictive back на Android 14+, на старых версиях —
    // плавный fallback; на iOS — купертино-сдвиг.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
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
    // Волна 3 (аудит 5.10): токены Expressive — формы/стекло/движение —
    // часть ThemeData: экраны берут их через DazedTokens.of(context),
    // хардкод значений на экранах запрещён.
    extensions: [DazedTokens.fromScheme(scheme)],
    visualDensity: VisualDensity.standard,
  );
}

TextStyle _tooltipTextStyle(ColorScheme scheme) =>
    TextStyle(color: scheme.onInverseSurface, fontSize: 12, height: 1.2);
