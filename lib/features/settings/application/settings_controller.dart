import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/app.dart';
import '../../../core/network/doh_resolver.dart';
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

  SettingsState copyWith({
    ThemeMode? themeMode,
    AppLanguage? language,
    bool? wifiOnly,
    int? cacheLimitMb,
    bool? autoUpdateCheck,
    DohPreset? dohPreset,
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
