import 'package:dazed/app/app.dart';
import 'package:dazed/core/network/doh_resolver.dart';
import 'package:dazed/features/settings/application/settings_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// R-17: настройки DoH — персистентность пресета и применение к сети
/// (DohGate) при старте и смене.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DohGate.apply(DohPreset.off);
  });

  tearDown(() {
    DohGate.apply(DohPreset.off);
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

  test('по умолчанию DoH выключен (системный DNS)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final state = container.read(settingsControllerProvider);
    expect(state.dohPreset, DohPreset.off);
    expect(DohGate.enabled, isFalse);
  });

  test('setDoh(cloudflare): сохраняется в prefs и включается сразу', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final controller = container.read(settingsControllerProvider.notifier);

    controller.setDoh(DohPreset.cloudflare);
    expect(
      container.read(settingsControllerProvider).dohPreset,
      DohPreset.cloudflare,
    );
    expect(DohGate.enabled, isTrue);
    expect(DohGate.label, 'Cloudflare');
    expect(
      container.read(sharedPreferencesProvider).getString('network.doh'),
      'cloudflare',
    );
  });

  test(
    'setDoh(custom): валидный URL включается, невалидный игнорируется',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(settingsControllerProvider.notifier);

      controller.setDoh(DohPreset.custom, customUrl: 'http://insecure.example');
      expect(DohGate.enabled, isFalse);
      expect(
        container.read(settingsControllerProvider).dohCustomUrl,
        'http://insecure.example',
      );

      controller.setDoh(
        DohPreset.custom,
        customUrl: 'https://dns.example.com/query',
      );
      expect(DohGate.enabled, isTrue);
      expect(DohGate.label, 'dns.example.com');
    },
  );

  test(
    'пресет восстанавливается из prefs при пересоздании контейнера',
    () async {
      final container = await makeContainer(
        initial: <String, Object>{'network.doh': 'google'},
      );
      addTearDown(container.dispose);
      expect(
        container.read(settingsControllerProvider).dohPreset,
        DohPreset.google,
      );
      expect(DohGate.enabled, isTrue);
      expect(DohGate.label, 'Google');
    },
  );
}
