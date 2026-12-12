import 'dart:async';
import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/app/app.dart';
import 'package:dazed/features/updates/data/update_manifest.dart';
import 'package:dazed/features/updates/data/update_service.dart';
import 'package:dazed/features/updates/presentation/update_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.1.33: компактный диалог больше не тащит changelog и прогресс —
/// у них отдельный экран [UpdateScreen]. Проверяем рендер и поток
/// «Обновить → прогресс → установка» с подменой сервиса.
class _FakeUpdateService implements UpdateService {
  int downloadCalls = 0;
  int installCalls = 0;
  bool canInstall = true;

  @override
  Future<UpdateCheckResult> check({bool force = false}) async {
    return const UpdateUpToDate();
  }

  @override
  Future<String> downloadApk(
    UpdateAvailable available, {
    required void Function(int received, int? total) onProgress,
    bool Function()? cancelled,
  }) async {
    downloadCalls++;
    final total = available.apk.sizeBytes;
    for (final step in [1, 2, 3]) {
      if (cancelled?.call() == true) throw const UpdateCancelled();
      onProgress(total * step ~/ 3, total);
    }
    final tmp = File(
      '${Directory.systemTemp.path}/update_screen_test_$downloadCalls.apk',
    )..writeAsStringSync('apk');
    return tmp.path;
  }

  @override
  Future<bool> canRequestInstall() async => canInstall;

  @override
  Future<void> openInstallPermissionSettings() async {}

  @override
  Future<bool> install(String apkPath) async {
    installCalls++;
    return true;
  }
}

const String _sha256 =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; // 64 символа

UpdateAvailable _available() => UpdateAvailable(
  manifest: const UpdateManifest(
    manifestVersion: 1,
    version: '0.1.34',
    versionCode: 1034,
    packageId: 'app.dazed',
    minSdk: 24,
    releaseDate: '2026-12-12',
    notes: '## v0.1.34\n- Исправления экранов',
    apks: <String, UpdateApk>{},
  ),
  apk: const UpdateApk(
    fileName: 'Dazed-0.1.34-arm64-v8a.apk',
    sizeBytes: 20000000,
    sha256: _sha256,
    versionCode: 3034,
  ),
  apkUrl: 'https://github.com/x/y.apk',
  versionName: '0.1.34',
);

Future<Widget> _host(Widget child, _FakeUpdateService service) async {
  // stringsProvider → settingsControllerProvider → sharedPreferences.
  // Язык фиксируем ('ru' — формат ключа 'app.language' в SettingsState):
  // локаль тестовой машины может быть любой.
  SharedPreferences.setMockInitialValues(<String, Object>{
    'app.language': 'ru',
  });
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      updateServiceProvider.overrideWithValue(service),
      sharedPreferencesProvider.overrideWithValue(prefs),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('экран показывает changelog и кнопку без автозапуска', (
    tester,
  ) async {
    final service = _FakeUpdateService();
    await tester.pumpWidget(
      await _host(
        UpdateScreen(available: _available(), autoStart: false),
        service,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Обновление'), findsOneWidget); // заголовок экрана
    expect(find.text('Что нового'), findsOneWidget); // секция changelog
    expect(find.text('0.1.34'), findsOneWidget); // бейдж версии
    expect(find.text('Обновить'), findsOneWidget); // CTA
    expect(service.downloadCalls, 0); // автозапуска не было
  });

  testWidgets('«Обновить» → прогресс → установка', (tester) async {
    final service = _FakeUpdateService();
    await tester.pumpWidget(
      await _host(
        UpdateScreen(available: _available(), autoStart: false),
        service,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Обновить'));
    // Спиннер фазы установки — бесконечная анимация: pumpAndSettle не
    // сходится, жду фиксированными шагами.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(service.downloadCalls, 1);
    expect(service.installCalls, 1);
    // Фаза «запускаем установку» видна; кнопки отмены больше нет.
    expect(find.text('Запускаем установку…'), findsOneWidget);
    expect(find.text('Отмена'), findsNothing);
  });

  testWidgets('автозапуск: экран открыт по «Обновить» — качает сразу', (
    tester,
  ) async {
    final service = _FakeUpdateService();
    await tester.pumpWidget(
      await _host(
        UpdateScreen(available: _available(), autoStart: true),
        service,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(service.downloadCalls, 1);
    expect(find.text('Запускаем установку…'), findsOneWidget);
  });

  testWidgets('отмена во время загрузки возвращает кнопку «Обновить»', (
    tester,
  ) async {
    final service = _SlowFakeService();
    await tester.pumpWidget(
      await _host(
        UpdateScreen(available: _available(), autoStart: true),
        service,
      ),
    );
    await tester.pump(); // запуск загрузки
    await tester.pumpAndSettle();

    expect(find.text('Отмена'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    // Тап выставил флаг отмены; загрузка ждёт его в [gate].
    service.gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Загрузка отменена'), findsOneWidget);
    expect(find.text('Обновить'), findsOneWidget); // можно запустить заново
  });
}

/// Сервис с незавершаемой загрузкой: прогресс стоит на нуле, пока тест
/// не завершит [gate] (busy-loop с таймерами не дружит с fakeAsync).
class _SlowFakeService extends _FakeUpdateService {
  final Completer<void> gate = Completer<void>();

  @override
  Future<String> downloadApk(
    UpdateAvailable available, {
    required void Function(int received, int? total) onProgress,
    bool Function()? cancelled,
  }) async {
    downloadCalls++;
    onProgress(0, available.apk.sizeBytes);
    await gate.future;
    if (cancelled?.call() != true) {
      throw StateError('ожидали отмену, её не было');
    }
    throw const UpdateCancelled();
  }
}
