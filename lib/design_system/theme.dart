// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'customization.dart';
import 'dazed_tokens.dart';
import 'tokens.dart';

/// Тема «CloudBox M3» (спека upload/cloudbox_m3_design_system.md —
/// источник целевого дизайна).
///
/// Палитра: точные значения тёмной темы из спеки; светлая — тональная
/// производная тех же hue (scripts/compute_light_palette.py, пары контраста
/// проверяются тестом contrast_test.dart). Иерархия — тональные слои M3
/// без жёстких границ: cards surface-container, поиск/баннеры — high,
/// модальные — highest. Формы: карточки 16, чипы/бейджи 8, миниатюры 12,
/// кнопки-пилюли и поиск — стадион, extended FAB 16 (спека), диалоги 28.
///
/// Шрифты: Red Hat Display — заголовки (кириллица — fallback Commissioner:
/// у RHD нет кириллицы), Commissioner — UI/текст, Spline Sans Mono —
/// URL, размеры и счётчики (tabular).
ColorScheme _darkScheme() => const ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFC3C3EE),
  onPrimary: Color(0xFF3C3D61),
  primaryContainer: Color(0xFF4E4F74),
  onPrimaryContainer: Color(0xFFE2E0FF),
  secondary: Color(0xFFC5C4DD),
  onSecondary: Color(0xFF3E3E52),
  secondaryContainer: Color(0xFF393A4D),
  onSecondaryContainer: Color(0xFFBEBDD5),
  tertiary: Color(0xFFFEDEFF),
  onTertiary: Color(0xFF694A6F),
  tertiaryContainer: Color(0xFFF5CDF9),
  onTertiaryContainer: Color(0xFF604266),
  error: Color(0xFFF97386),
  onError: Color(0xFF490013),
  errorContainer: Color(0xFF871C34),
  onErrorContainer: Color(0xFFFF97A3),
  surface: Color(0xFF0E0E12),
  onSurface: Color(0xFFE7E4F0),
  surfaceContainerLowest: Color(0xFF000000),
  surfaceContainerLow: Color(0xFF131318),
  surfaceContainer: Color(0xFF191920),
  surfaceContainerHigh: Color(0xFF1F1F26),
  surfaceContainerHighest: Color(0xFF25252E),
  onSurfaceVariant: Color(0xFFACAAB5),
  outline: Color(0xFF75747F),
  outlineVariant: Color(0xFF474750),
  inverseSurface: Color(0xFFFCF8FE),
  onInverseSurface: Color(0xFF55545A),
  inversePrimary: Color(0xFF5B5C81),
  surfaceDim: Color(0xFF0E0E12),
  surfaceBright: Color(0xFF2B2B34),
  surfaceTint: Color(0xFFC3C3EE),
  scrim: Color(0xFF000000),
  shadow: Color(0xFF000000),
);

/// Светлая тема — тональная производная тёмной (тот же hue, роли M3):
/// primary = inverse-primary спеки, surface = inverse-surface спеки.
ColorScheme _lightScheme() => const ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF5B5C81),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFE2E0FF),
  onPrimaryContainer: Color(0xFF23244B),
  secondary: Color(0xFF5D5C70),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFE8E8ED),
  onSecondaryContainer: Color(0xFF28272F),
  tertiary: Color(0xFF834785),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFF3E1F4),
  onTertiaryContainer: Color(0xFF3A1C3B),
  error: Color(0xFFAD3949),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFF2DFE1),
  onErrorContainer: Color(0xFF3F171D),
  surface: Color(0xFFFCF8FE),
  onSurface: Color(0xFF1F1D25),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFF6F6F6),
  surfaceContainer: Color(0xFFEFEFF0),
  surfaceContainerHigh: Color(0xFFE9E9EA),
  surfaceContainerHighest: Color(0xFFE1E1E3),
  onSurfaceVariant: Color(0xFF4B4A4F),
  outline: Color(0xFF79787D),
  outlineVariant: Color(0xFFD0D0D2),
  inverseSurface: Color(0xFF302D39),
  onInverseSurface: Color(0xFFF2F1F3),
  inversePrimary: Color(0xFFC3C3EE),
  surfaceDim: Color(0xFFD5D3D9),
  surfaceBright: Color(0xFFFCF8FE),
  surfaceTint: Color(0xFF5B5C81),
  scrim: Color(0xFF000000),
  shadow: Color(0xFF000000),
);

// Фидбек 2026-12-10 (п.7): выбор шрифта интерфейса. headline — семейство
// заголовков, body — семейство текста; при пользовательском шрифте оба
// получают выбранное семейство (fallback — Commissioner).
TextTheme _textTheme({required String headline, required String body}) =>
    TextTheme(
      // Заголовки — Red Hat Display; кириллица (у RHD её нет) уходит
      // в fallback Commissioner — тот же геометричный стиль.
      headlineLarge: TextStyle(
        fontFamily: headline,
        fontFamilyFallback: [body],
        fontSize: 28,
        height: 36 / 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
      ),
      headlineMedium: TextStyle(
        fontFamily: headline,
        fontFamilyFallback: [body],
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: TextStyle(
        fontFamily: headline,
        fontFamilyFallback: [body],
        fontSize: 20,
        height: 26 / 20,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: TextStyle(
        fontFamily: headline,
        fontFamilyFallback: [body],
        fontSize: 20,
        height: 26 / 20,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: const TextStyle(
        fontSize: 16,
        height: 24 / 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      titleSmall: const TextStyle(
        fontSize: 14,
        height: 20 / 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      bodyLarge: const TextStyle(
        fontSize: 16,
        height: 24 / 16,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.15,
      ),
      bodyMedium: const TextStyle(
        fontSize: 14,
        height: 20 / 14,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.15,
      ),
      bodySmall: const TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.2,
      ),
      labelLarge: const TextStyle(
        fontSize: 14,
        height: 20 / 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      labelMedium: const TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.3,
      ),
      labelSmall: const TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.3,
      ),
    );

ThemeData buildLightTheme({UiFont font = UiFont.system}) =>
    _base(_lightScheme(), font);

ThemeData buildDarkTheme({UiFont font = UiFont.system}) =>
    _base(_darkScheme(), font);

ThemeData _base(ColorScheme scheme, UiFont font) {
  final headline = font.fontFamily ?? Ds.fontHeadline;
  final body = font.fontFamily ?? Ds.fontBody;
  return ThemeData(
    useMaterial3: true,
    fontFamily: body,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    textTheme: _textTheme(headline: headline, body: body),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: headline,
        fontFamilyFallback: [body],
        color: scheme.onSurface,
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
      ),
      margin: const EdgeInsets.symmetric(horizontal: Ds.s16, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(Ds.minTouchTarget, Ds.minTouchTarget),
        // Кнопка-пилюля (спека: full для стандартных кнопок).
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(Ds.minTouchTarget, Ds.minTouchTarget),
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(Ds.minTouchTarget, Ds.minTouchTarget),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      // Outlined-поле (спека: бордер primary/60, фокус — primary).
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
        borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.6)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Ds.s16,
        vertical: Ds.s12,
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Ds.s16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
      ),
    ),
    dialogTheme: DialogThemeData(
      // Спека: модальные окна и шиты — surface-container-highest.
      backgroundColor: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ds.r28),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      // Спека CloudBox: extended FAB — радиус 16 (md), не стадион.
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      extendedTextStyle: TextStyle(
        fontFamily: body,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ds.r16),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(Ds.r8),
      ),
      textStyle: TextStyle(
        color: scheme.onInverseSurface,
        fontSize: 12,
        height: 1.2,
        fontFamily: body,
      ),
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
        borderRadius: BorderRadius.circular(Ds.r16),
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
    // Волна 3 (аудит 5.10): токены Expressive — стекло/движение — часть
    // ThemeData: экраны берут их через DazedTokens.of(context).
    extensions: [DazedTokens.fromScheme(scheme)],
    visualDensity: VisualDensity.standard,
  );
}
