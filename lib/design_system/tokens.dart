// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Семантические токены дизайн-системы «CloudBox M3»
/// (спека upload/cloudbox_m3_design_system.md, волна «CloudBox»).
///
/// Шаг сетки 4 dp: 4/8/12/16/24/32; радиусы спеки: sm 8 (чипы/бейджи),
/// DEFAULT 12 (миниатюры), md 16 (карточки/extended FAB), xl 28 (диалоги),
/// full — стадион (кнопки, поиск, пилюли). Палитра — точные значения
/// спеки; светлая тема — тональная производная (scripts/compute_light_palette.py).
abstract final class Ds {
  // Семейства шрифтов (pubspec: assets/fonts).
  static const String fontHeadline = 'RedHatDisplay';
  static const String fontBody = 'Commissioner';
  static const String fontMono = 'SplineSansMono';

  // Успех/ошибка — только семантика, не декор (спека: success #8CD790).
  static const Color successDark = Color(0xFF8CD790);
  static const Color onSuccessDark = Color(0xFF0B3814);
  static const Color successLight = Color(0xFF2B8D30);
  static const Color onSuccessLight = Color(0xFFFFFFFF);

  // Шаг сетки 4 dp
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;

  // Радиусы (шкала CloudBox: sm 8, DEFAULT 12, md 16, xl 28)
  static const double r8 = 8;
  static const double r12 = 12;
  static const double r16 = 16;
  static const double r24 = 24;
  static const double r28 = 28;

  // Минимальная зона нажатия (доступность)
  static const double minTouchTarget = 48;

  // Волна 3 (раздел 6.8 аудита): минимальный размер FAB — 56×56 dp.
  static const double fabExtent = 56;

  // R-19: моноширинный размер диагностики — по спеке mono-sm (12).
  static const double monoFontSize = 12;

  // R-03: брейкпоинты адаптивной раскладки (Material window classes).
  // 600 dp — двухпанельная раскладка (NavigationRail), 840 dp — сетка
  // превью и расширенные карточки (расширенная средняя/растянутая).
  static const double adaptivePaneMin = 600;
  static const double adaptiveGridMin = 840;

  // Длительность анимаций 150–250 мс (скелетоны/вход — до 350 мс)
  static const Duration animFast = Duration(milliseconds: 150);
  static const Duration animNormal = Duration(milliseconds: 250);
  static const Duration animSlow = Duration(milliseconds: 350);

  // Кривые Material 3: emphasized-in-out для перемещений, ease-out для входа.
  static const Curve emphasized = Cubic(0.2, 0, 0, 1);
  static const Curve easeOut = Cubic(0.05, 0.7, 0.1, 1);
}
