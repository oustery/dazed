// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Семантические токены дизайн-системы «Quiet Orbit» (раздел 4 плана).
///
/// Шаг сетки 4 dp: 4/8/12/16/24/32; радиусы 8/12/16/24.
/// Стартовый seed #6878E8; тёмная поверхность #111318.
abstract final class Ds {
  // Цвет бренда
  static const Color seed = Color(0xFF6878E8);
  static const Color darkSurface = Color(0xFF111318);
  static const Color darkSurfaceContainer = Color(0xFF1D2026);
  static const Color lightSurfaceContainer = Color(0xFFF1F2F8);

  // Успех/ошибка — только семантика, не декор
  static const Color successDark = Color(0xFF7BD8A8);
  static const Color successLight = Color(0xFF1E7A45);

  // Шаг сетки 4 dp
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;

  // Радиусы
  static const double r8 = 8;
  static const double r12 = 12;
  static const double r16 = 16;
  static const double r24 = 24;

  // Минимальная зона нажатия (доступность)
  static const double minTouchTarget = 48;

  // Волна 3 (раздел 6.8 аудита): минимальный размер FAB — 56×56 dp.
  static const double fabExtent = 56;

  // R-19: моноширинный размер диагностики выведен в токен — прежде
  // fontSize: 11 дублировался литералом в диалоге диагностики.
  static const double fontMono = 11;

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
