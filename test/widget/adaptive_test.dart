import 'dart:io';

import 'package:dazed/app/app.dart';
import 'package:dazed/core/network/network_status.dart';
import 'package:dazed/features/browser/data/folder_cache.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/l10n/strings.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_provider.dart';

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

/// R-03 (адаптивная раскладка) и R-15 (баннер сети) на уровне виджетов.
/// Интеграционные сценарии (R-25) проверяют то же на живом эмуляторе.
///
/// ВАЖНО: в testWidgets dart:io не выполняется (события файлового I/O не
/// доставляются в fake-async, а runAsync их не спасает) — поэтому стор
/// подменяется на in-memory, а SharedPreferences — на mock. Файловые
/// контуры проверяют юнит-тесты store и интеграционные сценарии.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final en = Strings.resolve(AppLanguage.english, systemLocaleCode: 'en');

  LinkSource seedSource() => LinkSource(
    id: 'src1',
    provider: ProviderId.yandexDisk,
    url: 'https://disk.yandex.ru/d/testpublic',
    publicId: 'https://disk.yandex.ru/d/testpublic',
    title: 'Source One',
    note: '',
    favorite: false,
    addedAt: DateTime(2026, 1, 1),
    isRootFile: false,
  );

  Future<void> pumpWithWidth(
    WidgetTester tester,
    double width, {
    bool offline = false,
    List<LinkSource> sources = const [],
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // v0.1.16: онбординг показывается до первого запуска — тесты
    // раскладки начинаются с него уже пройденным.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'onboarding.done': true,
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app.language', 'english');

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryStoreProvider.overrideWithValue(
          MemoryLibraryStore([...sources]),
        ),
        folderCacheProvider.overrideWithValue(
          FolderCache(file: File('/dev/null/nonexistent_cache')),
        ),
        providerRegistryProvider.overrideWithValue(fakeRegistry()),
        if (offline)
          networkStatusProvider.overrideWith(
            (ref) => Stream.value(NetStatus.offline),
          ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DazedApp()),
    );
    // Загрузка библиотеки мгновенна (in-memory); ограниченная прокачка —
    // pumpAndSettle не нужен (обновление сети в фоне не рисует кадров).
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('>=600 dp: двухпанельная раскладка с NavigationRail', (
    tester,
  ) async {
    await pumpWithWidth(tester, 700, sources: [seedSource()]);
    expect(find.byType(NavigationRail), findsOneWidget);
    // Список, а не сетка: сетка только от 840 dp. Волна 3: список —
    // слайвер (CustomScrollView + стеклянная шапка при скролле).
    expect(find.byType(SliverGrid), findsNothing);
    expect(find.byType(SliverList), findsWidgets);
    expect(find.text('Source One'), findsOneWidget);
  });

  testWidgets('>=840 dp: сетка карточек источников (R-03)', (tester) async {
    await pumpWithWidth(tester, 1000, sources: [seedSource()]);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.text('Source One'), findsOneWidget);
  });

  testWidgets('<600 dp: одноколоночная раскладка без rail', (tester) async {
    await pumpWithWidth(tester, 400, sources: [seedSource()]);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Source One'), findsOneWidget);
  });

  testWidgets('офлайн: баннер сети виден, библиотека работает (R-15)', (
    tester,
  ) async {
    await pumpWithWidth(tester, 400, offline: true);
    expect(find.text(en.offlineBanner), findsOneWidget);
    // Пустая библиотека локальна — работает и в офлайне.
    expect(find.text(en.libraryEmptyTitle), findsOneWidget);
  });
}
