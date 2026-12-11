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

/// Вариант иконки приложения (activity-alias, смена через платформенный
/// канал): «Стандарт» — монограмма «D»; фидбек 2026-12-11 — «Orbit»
/// (плей-кнопка на орбите ссылки) и «Prism» (стеклянная призма) вместо
/// прежних Onyx/Aurora/Sunset.
enum AppIconVariant { dazed, orbit, prism }

extension AppIconVariantX on AppIconVariant {
  /// Идентификатор, передаваемый в платформенный канал
  /// (MainActivity.applyLauncherIcon).
  String get id => name;

  /// Основной цвет подложки варианта — для предпросмотра во Flutter.
  String get backgroundHex => switch (this) {
    AppIconVariant.dazed => '#2A2E45',
    AppIconVariant.orbit => '#1B1C26',
    AppIconVariant.prism => '#0D0E17',
  };

  /// Цвет глифа и кольца.
  String get foregroundHex => switch (this) {
    AppIconVariant.dazed => '#C3C3EE',
    AppIconVariant.orbit => '#A9ACF0',
    AppIconVariant.prism => '#B9BFF0',
  };

  static AppIconVariant decode(String? v) => switch (v) {
    'orbit' => AppIconVariant.orbit,
    'prism' => AppIconVariant.prism,
    _ => AppIconVariant.dazed,
  };
}
