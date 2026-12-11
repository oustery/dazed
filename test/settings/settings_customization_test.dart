import 'package:dazed/app/app.dart';
import 'package:dazed/app/platform_channel.dart';
import 'package:dazed/design_system/customization.dart';
import 'package:dazed/features/settings/application/settings_controller.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Фидбек 2026-12-10 (п.7, п.8): кастомизация — шрифт, иконка, тема
/// «матовое шумовое стекло». Контракт: выбор сохраняется в prefs,
/// состояние применяется немедленно; вызовы платформенного канала для
/// иконки в тестовой среде деградируют (MissingPluginException → false),
/// но сохранение выбора не теряют.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ProviderContainer> makeContainer({
    Map<String, Object> initial = const <String, Object>{},
  }) async {
    SharedPreferences.setMockInitialValues(initial);
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
  }

  test(
    'по умолчанию: системный шрифт, стандартная иконка, стекло включено',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final state = container.read(settingsControllerProvider);
      expect(state.uiFont, UiFont.system);
      expect(state.appIcon, AppIconVariant.dazed);
      expect(
        state.glassEnabled,
        isTrue,
        reason: 'стекло — прежний вид приложения',
      );
      expect(state.glassSigma, 20);
      expect(state.glassNoise, 0);
    },
  );

  test(
    'setUiFont: сохраняется в prefs и восстанавливается при старте',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(settingsControllerProvider.notifier);
      controller.setUiFont(UiFont.manrope);
      expect(container.read(settingsControllerProvider).uiFont, UiFont.manrope);

      final restored = await makeContainer(initial: {'ui.font': 'manrope'});
      addTearDown(restored.dispose);
      expect(restored.read(settingsControllerProvider).uiFont, UiFont.manrope);
    },
  );

  test(
    'setAppIcon: выбор сохраняется даже без платформенного канала (false)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(settingsControllerProvider.notifier);
      // Фидбек п.7 (исправление): метод асинхронный, результат —
      // «применила ли платформа вариант». В тестовой среде канал
      // отсутствует: MissingPluginException → false, но выбор сохранён.
      final applied = await controller.setAppIcon(AppIconVariant.sunset);
      expect(applied, isFalse);
      expect(
        container.read(settingsControllerProvider).appIcon,
        AppIconVariant.sunset,
      );

      final restored = await makeContainer(initial: {'ui.appIcon': 'sunset'});
      addTearDown(restored.dispose);
      expect(
        restored.read(settingsControllerProvider).appIcon,
        AppIconVariant.sunset,
        reason: 'выбор применяется заново при старте после обновления',
      );
    },
  );

  test(
    'setAppIcon: платформа применила вариант (true) и получила id',
    () async {
      const channel = MethodChannel('dazed/platform');
      final invoked = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            invoked.add('${call.method}:${call.arguments['id']}');
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final container = await makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(settingsControllerProvider.notifier);
      final applied = await controller.setAppIcon(AppIconVariant.aurora);
      expect(applied, isTrue);
      expect(
        container.read(settingsControllerProvider).appIcon,
        AppIconVariant.aurora,
      );
      expect(invoked, [
        'setAppIcon:aurora',
      ], reason: 'в канал уходит id варианта для applyLauncherIcon');
    },
  );

  test(
    'DazedPlatform.restartApp: вызов канала выполняется без исключений',
    () async {
      const channel = MethodChannel('dazed/platform');
      final invoked = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            invoked.add(call.method);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await DazedPlatform.restartApp();
      expect(invoked, [
        'restartApp',
      ], reason: 'после успешной смены иконки экран вызывает перезапуск');
    },
  );

  test(
    'стекло: переключатель и зажим параметров (sigma 0..30, шум 0..0.6)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(settingsControllerProvider.notifier);

      controller.setGlassEnabled(false);
      expect(container.read(settingsControllerProvider).glassEnabled, isFalse);

      controller.setGlassSigma(45);
      controller.setGlassNoise(2.0);
      final clamped = container.read(settingsControllerProvider);
      expect(clamped.glassSigma, 30.0);
      expect(clamped.glassNoise, 0.6);

      controller.setGlassSigma(-3);
      expect(container.read(settingsControllerProvider).glassSigma, 0.0);

      final restored = await makeContainer(
        initial: {
          'ui.glass.enabled': false,
          'ui.glass.sigma': 12.0,
          'ui.glass.noise': 0.25,
        },
      );
      addTearDown(restored.dispose);
      final state = restored.read(settingsControllerProvider);
      expect(state.glassEnabled, isFalse);
      expect(state.glassSigma, 12.0);
      expect(state.glassNoise, 0.25);
    },
  );
}
