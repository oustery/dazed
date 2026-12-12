// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../design_system/customization.dart';
import '../design_system/theme.dart';
import '../core/log/log_service.dart';
import '../features/browser/data/folder_cache.dart';
import '../features/settings/application/settings_controller.dart';
import 'platform_channel.dart';
import 'router.dart';

/// Провайдер SharedPreferences, инициализируется в main() до runApp.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

/// Провайдер персистентного кеша страниц папок (R-10), инициализируется
/// в main() с каталогом поддержки приложения.
final folderCacheProvider = Provider<FolderCache>((ref) {
  throw UnimplementedError('folderCacheProvider must be overridden');
});

class DazedApp extends ConsumerStatefulWidget {
  const DazedApp({super.key});

  @override
  ConsumerState<DazedApp> createState() => _DazedAppState();
}

class _DazedAppState extends ConsumerState<DazedApp>
    with WidgetsBindingObserver {
  bool _notifPermissionAsked = false;
  bool _appIconReapplied = false;

  @override
  void initState() {
    super.initState();
    // Жизненный цикл приложения — в журнал (v0.1.13): паузы/возвраты
    // помогают сопоставить полевой отчёт с моментом обрыва загрузки.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    LogService.I.info(LogCategory.lifecycle, 'app lifecycle: ${state.name}');
  }

  /// Разрешение на уведомления (Android 13+): один системный запрос при
  /// первом запуске; отказ запоминается и не повторяется. Сетевая работа
  /// разрешений в рантайме не требует — INTERNET выдаётся при установке.
  Future<void> _askNotificationPermissionOnce() async {
    if (_notifPermissionAsked) return;
    _notifPermissionAsked = true;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs.getBool('notifPermissionAsked') ?? false) return;
    // v0.1.32 (исправление): флаг пишется ПОСЛЕ запроса, а не до. Прежде
    // мгновенное убийство процесса, пока системный диалог висел, навсегда
    // оставляло уведомления отключёнными (флаг уже в prefs, диалог
    // никогда не повторится).
    await DazedPlatform.requestNotificationPermission();
    await prefs.setBool('notifPermissionAsked', true);
  }

  /// Фидбек п.7: повторное применение выбранной иконки после обновления
  /// приложения — манифест сбрасывает enabled-состояние activity-alias,
  /// а выбор хранится в настройках. Вызов идемпотентен.
  Future<void> _reapplyAppIconOnce() async {
    if (_appIconReapplied) return;
    _appIconReapplied = true;
    final variant = ref.read(settingsControllerProvider).appIcon;
    if (variant != AppIconVariant.dazed) {
      await DazedPlatform.setAppIcon(variant);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final router = ref.watch(routerProvider);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _askNotificationPermissionOnce();
      _reapplyAppIconOnce();
    });

    return MaterialApp.router(
      title: 'Dazed',
      debugShowCheckedModeBanner: false,
      // Фидбек п.7: выбранный шрифт передаётся в обе темы.
      theme: buildLightTheme(font: settings.uiFont),
      darkTheme: buildDarkTheme(font: settings.uiFont),
      themeMode: settings.themeMode,
      routerConfig: router,
    );
  }
}
