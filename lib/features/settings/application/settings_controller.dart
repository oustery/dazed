import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/app.dart';
import '../../../app/platform_channel.dart';
import '../../../core/network/doh_resolver.dart';
import '../../../design_system/customization.dart';
import '../../../l10n/strings.dart';

/// Состояние настроек. Хранится в SharedPreferences (локально, без облака).
class SettingsState {
  const SettingsState({
    required this.themeMode,
    required this.language,
    required this.wifiOnly,
    required this.cacheLimitMb,
    required this.autoUpdateCheck,
    required this.dohPreset,
    required this.uiFont,
    required this.appIcon,
    required this.glassEnabled,
    required this.glassSigma,
    required this.glassNoise,
    this.dohCustomUrl = '',
    this.downloadTreeUri,
  });

  /// v0.1.16: tree-URI SAF-папки для копий готовых файлов
  /// (null/пусто — только папка приложения).
  final String? downloadTreeUri;

  final ThemeMode themeMode;
  final AppLanguage language;
  final bool wifiOnly;

  /// Лимит кеша предпросмотров, МБ (стартовое значение из плана — 512).
  final int cacheLimitMb;

  /// Автоматическая проверка обновлений на старте (не чаще суток).
  final bool autoUpdateCheck;

  /// R-17: DNS-over-HTTPS — выбор пресета (по умолчанию выключен:
  /// системный DNS работает у большинства пользователей).
  final DohPreset dohPreset;

  /// R-17: собственный DoH-эндпоинт (только https).
  final String dohCustomUrl;

  /// Фидбек п.7: шрифт интерфейса (system — стандартная пара темы).
  final UiFont uiFont;

  /// Фидбек п.7: вариант иконки приложения (activity-alias).
  final AppIconVariant appIcon;

  /// Фидбек п.8: тема «матовое шумовое стекло». По умолчанию включена —
  /// так приложение выглядело с волны 3 аудита; выключение заменяет стекло
  /// сплошными поверхностями (нулевая цена GPU).
  final bool glassEnabled;

  /// Фидбек п.8: сила размытия (sigma 0..30).
  final double glassSigma;

  /// Фидбек п.8: плотность шума «иней» (0..0.6).
  final double glassNoise;

  SettingsState copyWith({
    ThemeMode? themeMode,
    AppLanguage? language,
    bool? wifiOnly,
    int? cacheLimitMb,
    bool? autoUpdateCheck,
    DohPreset? dohPreset,
    UiFont? uiFont,
    AppIconVariant? appIcon,
    bool? glassEnabled,
    double? glassSigma,
    double? glassNoise,
    String? dohCustomUrl,
    String? downloadTreeUri,
    bool clearDownloadTreeUri = false,
  }) => SettingsState(
    themeMode: themeMode ?? this.themeMode,
    language: language ?? this.language,
    wifiOnly: wifiOnly ?? this.wifiOnly,
    cacheLimitMb: cacheLimitMb ?? this.cacheLimitMb,
    autoUpdateCheck: autoUpdateCheck ?? this.autoUpdateCheck,
    dohPreset: dohPreset ?? this.dohPreset,
    uiFont: uiFont ?? this.uiFont,
    appIcon: appIcon ?? this.appIcon,
    glassEnabled: glassEnabled ?? this.glassEnabled,
    glassSigma: glassSigma ?? this.glassSigma,
    glassNoise: glassNoise ?? this.glassNoise,
    dohCustomUrl: dohCustomUrl ?? this.dohCustomUrl,
    downloadTreeUri: clearDownloadTreeUri
        ? null
        : (downloadTreeUri ?? this.downloadTreeUri),
  );

  static const defaults = SettingsState(
    themeMode: ThemeMode.system,
    language: AppLanguage.system,
    wifiOnly: true,
    cacheLimitMb: 512,
    autoUpdateCheck: true,
    dohPreset: DohPreset.off,
    uiFont: UiFont.system,
    appIcon: AppIconVariant.dazed,
    glassEnabled: true,
    glassSigma: 20,
    glassNoise: 0,
  );
}

class SettingsController extends Notifier<SettingsState> {
  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  SettingsState build() {
    final p = _prefs;
    final state = SettingsState(
      themeMode: _decodeTheme(p.getString('theme.mode')),
      language: _decodeLanguage(p.getString('app.language')),
      wifiOnly:
          p.getBool('downloads.wifiOnly') ?? SettingsState.defaults.wifiOnly,
      cacheLimitMb:
          p.getInt('cache.limitMb') ?? SettingsState.defaults.cacheLimitMb,
      autoUpdateCheck:
          p.getBool('updates.autoCheck') ??
          SettingsState.defaults.autoUpdateCheck,
      dohPreset: _decodeDoh(p.getString('network.doh')),
      dohCustomUrl: p.getString('network.dohCustom') ?? '',
      downloadTreeUri: p.getString('downloads.treeUri'),
      uiFont: UiFontX.decode(p.getString('ui.font')),
      appIcon: AppIconVariantX.decode(p.getString('ui.appIcon')),
      glassEnabled:
          p.getBool('ui.glass.enabled') ?? SettingsState.defaults.glassEnabled,
      glassSigma:
          p.getDouble('ui.glass.sigma') ?? SettingsState.defaults.glassSigma,
      glassNoise:
          p.getDouble('ui.glass.noise') ?? SettingsState.defaults.glassNoise,
    );
    // R-17: включённый DoH применяется к сети приложения сразу при старте
    // (и после восстановления настроек в тестах) — подключениям не нужно
    // ждать первого обращения к настройкам.
    DohGate.apply(state.dohPreset, customUrl: state.dohCustomUrl);
    return state;
  }

  static ThemeMode _decodeTheme(String? v) => switch (v) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static AppLanguage _decodeLanguage(String? v) => switch (v) {
    'ru' => AppLanguage.russian,
    'en' => AppLanguage.english,
    _ => AppLanguage.system,
  };

  static DohPreset _decodeDoh(String? v) => switch (v) {
    'cloudflare' => DohPreset.cloudflare,
    'google' => DohPreset.google,
    'custom' => DohPreset.custom,
    _ => DohPreset.off,
  };

  void setThemeMode(ThemeMode mode) {
    _prefs.setString('theme.mode', mode.name);
    state = state.copyWith(themeMode: mode);
  }

  void setLanguage(AppLanguage language) {
    _prefs.setString('app.language', language.name);
    state = state.copyWith(language: language);
  }

  void setWifiOnly(bool value) {
    _prefs.setBool('downloads.wifiOnly', value);
    state = state.copyWith(wifiOnly: value);
  }

  void setCacheLimitMb(int mb) {
    _prefs.setInt('cache.limitMb', mb.clamp(64, 4096));
    state = state.copyWith(cacheLimitMb: mb.clamp(64, 4096));
  }

  void setAutoUpdateCheck(bool value) {
    _prefs.setBool('updates.autoCheck', value);
    state = state.copyWith(autoUpdateCheck: value);
  }

  /// v0.1.16: место сохранения. null — папка приложения.
  void setDownloadTreeUri(String? uri) {
    if (uri == null || uri.isEmpty) {
      _prefs.remove('downloads.treeUri');
      state = state.copyWith(clearDownloadTreeUri: true);
      return;
    }
    _prefs.setString('downloads.treeUri', uri);
    state = state.copyWith(downloadTreeUri: uri);
  }

  /// R-17: смена DoH-пресета. Валидность custom-URL проверяется здесь же —
  /// невалидный сохраняется (пользователь видит ошибку в UI), но к сети не
  /// применяется: резолвер соберётся только из корректного эндпоинта.
  void setDoh(DohPreset preset, {String? customUrl}) {
    _prefs.setString('network.doh', preset.name);
    if (customUrl != null) {
      _prefs.setString('network.dohCustom', customUrl.trim());
    }
    state = state.copyWith(dohPreset: preset, dohCustomUrl: customUrl?.trim());
    DohGate.apply(state.dohPreset, customUrl: state.dohCustomUrl);
  }

  /// Фидбек п.7: шрифт интерфейса. Применяется пересборкой MaterialApp
  /// (app.dart передаёт шрифт в buildLightTheme/buildDarkTheme).
  void setUiFont(UiFont font) {
    _prefs.setString('ui.font', font.name);
    state = state.copyWith(uiFont: font);
  }

  /// Фидбек п.7: вариант иконки приложения. Выбор сохраняется локально,
  /// платформенный канал переключает activity-alias. Возвращает true, если
  /// платформа применила вариант (или он уже действует), false — канал
  /// недоступен (тесты/сбой): выбор остаётся сохранённым и применяется
  /// при следующем старте (app.dart). Экран по true предлагает перезапуск —
  /// лаунчер гарантированно показывает выбранный значок.
  Future<bool> setAppIcon(AppIconVariant variant) async {
    _prefs.setString('ui.appIcon', variant.name);
    state = state.copyWith(appIcon: variant);
    return DazedPlatform.setAppIcon(variant);
  }

  /// Фидбек п.8: переключатель и параметры стекла. Диапазоны совпадают
  /// со слайдерами настроек (sigma 0..30, шум 0..0.6).
  void setGlassEnabled(bool value) {
    _prefs.setBool('ui.glass.enabled', value);
    state = state.copyWith(glassEnabled: value);
  }

  void setGlassSigma(double sigma) {
    final clamped = sigma.clamp(0.0, 30.0);
    _prefs.setDouble('ui.glass.sigma', clamped);
    state = state.copyWith(glassSigma: clamped);
  }

  void setGlassNoise(double noise) {
    final clamped = noise.clamp(0.0, 0.6);
    _prefs.setDouble('ui.glass.noise', clamped);
    state = state.copyWith(glassNoise: clamped);
  }
}

final settingsControllerProvider =
    NotifierProvider<SettingsController, SettingsState>(SettingsController.new);

/// Строки локализации, зависящие от выбранного языка.
final stringsProvider = Provider<Strings>((ref) {
  final settings = ref.watch(settingsControllerProvider);
  return Strings.resolve(
    settings.language,
    systemLocaleCode: Platform.localeName,
  );
});

/// Каталог кеша предпросмотров (LRU-очистка по лимиту).
final previewCacheDirProvider = FutureProvider<Directory>((ref) async {
  final cache = await getTemporaryDirectory();
  final dir = Directory('${cache.path}${Platform.pathSeparator}dazed_previews');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
});
