/// Варианты кастомизации интерфейса (фидбек 2026-12-10, п.7 и п.8):
/// шрифт текста и вариант иконки приложения. Модели — в design_system,
/// сохранение и применение — в настройках и платформенном канале.
library;

/// Шрифт интерфейса. `system` — стандартная пара темы
/// (Red Hat Display для заголовков, Commissioner для текста).
enum UiFont { system, inter, manrope, jetbrainsMono }

extension UiFontX on UiFont {
  /// Семейство для TextStyle; null — стандартная пара темы.
  String? get fontFamily => switch (this) {
    UiFont.system => null,
    UiFont.inter => 'Inter',
    UiFont.manrope => 'Manrope',
    UiFont.jetbrainsMono => 'JetBrains Mono',
  };

  /// Короткая подпись варианта (имена семейств — константы, системный —
  /// из локализации).
  String get label => switch (this) {
    UiFont.system => 'system',
    UiFont.inter => 'Inter',
    UiFont.manrope => 'Manrope',
    UiFont.jetbrainsMono => 'JetBrains',
  };

  static UiFont decode(String? v) => switch (v) {
    'inter' => UiFont.inter,
    'manrope' => UiFont.manrope,
    'jetbrainsMono' => UiFont.jetbrainsMono,
    _ => UiFont.system,
  };
}

/// Вариант иконки приложения: монограмма «D» с кольцом на подложке
/// разного цвета (activity-alias, смена через платформенный канал).
enum AppIconVariant { dazed, onyx, aurora, sunset }

extension AppIconVariantX on AppIconVariant {
  /// Идентификатор, передаваемый в платформенный канал
  /// (MainActivity.applyLauncherIcon).
  String get id => name;

  /// Основной цвет подложки варианта — для предпросмотра во Flutter.
  String get backgroundHex => switch (this) {
    AppIconVariant.dazed => '#2A2E45',
    AppIconVariant.onyx => '#1A2330',
    AppIconVariant.aurora => '#231A4A',
    AppIconVariant.sunset => '#2E1C12',
  };

  /// Цвет глифа и кольца.
  String get foregroundHex => switch (this) {
    AppIconVariant.dazed => '#C3C3EE',
    AppIconVariant.onyx => '#F2F4F8',
    AppIconVariant.aurora => '#9AA6FF',
    AppIconVariant.sunset => '#EFA96E',
  };

  static AppIconVariant decode(String? v) => switch (v) {
    'onyx' => AppIconVariant.onyx,
    'aurora' => AppIconVariant.aurora,
    'sunset' => AppIconVariant.sunset,
    _ => AppIconVariant.dazed,
  };
}
