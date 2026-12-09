import 'dart:io';

import 'package:dazed/app/app.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/features/browser/data/folder_cache.dart';
import '../helpers/fake_provider.dart';
import 'package:dazed/core/log/log_service.dart';
import 'package:dazed/features/settings/presentation/settings_screen.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.1.15: регресс-тест «Cannot use ref after the widget was disposed»
/// (полевой лог v0.1.14: #61/#82/#128/#168 — стабильно после закрытия
/// настроек). Причина: late final-инициализатор поля выполнялся при
/// первом обращении — из dispose(), когда ref уже нельзя читать.
/// In-memory стор для виджет-тестов: файловый I/O внутри testWidgets не
/// выполняется (dart:io события не доставляются в fake-async). Конструктор
/// LibraryStore I/O не делает — подмена безопасна.
class MemoryLibraryStore extends LibraryStore {
  MemoryLibraryStore(this.sources) : super(directory: Directory.systemTemp);

  final List<LinkSource> sources;

  @override
  Future<List<LinkSource>> load() async => sources;

  @override
  Future<void> save(List<LinkSource> sources) async {}
}

void main() {
  testWidgets('сценарий полевого лога: настройки → назад → пауза', (
    tester,
  ) async {
    LogService.resetForTests();
    SharedPreferences.setMockInitialValues({'onboarding.done': true});
    final prefs = await SharedPreferences.getInstance();

    // R-03-инфраструктура v0.1.14: библиотека и кеш папок — ин-мемори.
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryStoreProvider.overrideWithValue(MemoryLibraryStore(const [])),
        folderCacheProvider.overrideWithValue(
          FolderCache(file: File('/dev/null/nonexistent_cache')),
        ),
        providerRegistryProvider.overrideWithValue(fakeRegistry()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DazedApp()),
    );
    await tester.pumpAndSettle();

    // Открыть настройки (из библиотеки), закрыть, подождать 700 мс —
    // окно появления ошибки из полевого лога (unmount + finalize).
    await tester.tap(find.byIcon(Icons.settings_outlined).first);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    // Финализация дерева не должна бросать «Cannot use ref...».
    expect(tester.takeException(), isNull);
    LogService.resetForTests();
  });
}
