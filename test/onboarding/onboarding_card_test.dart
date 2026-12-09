import 'dart:io';

import 'package:dazed/app/app.dart';
import 'package:dazed/core/network/network_status.dart';
import 'package:dazed/features/browser/data/folder_cache.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/features/onboarding/presentation/onboarding_card.dart';
import 'package:dazed/l10n/strings.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_provider.dart';

/// Волна 3 (аудит 5.7): онбординг-карточка первого запуска над пустой
/// библиотекой. Текст ≤ 2 предложений, «Понятно» и системный «назад»
/// закрывают навсегда (prefs `onboarding.card.done`), чип «Как это
/// работает» разворачивает короткую анимацию приёма ссылки.
///
/// In-memory стор: файловый I/O внутри testWidgets не выполняется
/// (как в adaptive_test).
class MemoryLibraryStore extends LibraryStore {
  MemoryLibraryStore(this.sources) : super(directory: Directory.systemTemp);

  final List<LinkSource> sources;

  @override
  Future<List<LinkSource>> load() async => sources;

  @override
  Future<void> save(List<LinkSource> sources) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final ru = Strings.resolve(AppLanguage.russian);

  Future<ProviderContainer> makeContainer({bool cardDone = false}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'onboarding.done': true,
      'app.language': 'ru',
      if (cardDone) 'onboarding.card.done': true,
    });
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryStoreProvider.overrideWithValue(MemoryLibraryStore(const [])),
        folderCacheProvider.overrideWithValue(
          FolderCache(file: File('/dev/null/nonexistent_cache')),
        ),
        providerRegistryProvider.overrideWithValue(fakeRegistry()),
        networkStatusProvider.overrideWith(
          (ref) => Stream.value(NetStatus.online),
        ),
      ],
    );
  }

  Future<void> pumpApp(WidgetTester tester, ProviderContainer container) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DazedApp()),
    );
    // Ограниченная прокачка: загрузка библиотеки мгновенна, сетевой
    // стартап-контур кадров не рисует (как в adaptive_test).
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
    'карточка показана над пустой библиотекой, текст ≤ 2 предложений',
    (tester) async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      await pumpApp(tester, container);

      expect(find.byType(OnboardingCard), findsOneWidget);
      expect(find.text(ru.obCardText), findsOneWidget);
      expect(find.text(ru.obCardGotIt), findsOneWidget);
      expect(find.text(ru.obCardHow), findsOneWidget);
      // Текст карточки — два предложения (аудит 5.7), проверяем по точкам.
      final sentences = ru.obCardText
          .split('.')
          .where((part) => part.trim().isNotEmpty);
      expect(sentences.length, 2);
      // Пустое состояние остаётся ниже карточки.
      expect(find.text(ru.libraryEmptyTitle), findsOneWidget);
    },
  );

  testWidgets('«Понятно» закрывает карточку и ставит pref навсегда', (
    tester,
  ) async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    await tester.tap(find.text(ru.obCardGotIt));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text(ru.obCardText), findsNothing);
    expect(
      container.read(sharedPreferencesProvider).getBool('onboarding.card.done'),
      isTrue,
    );
  });

  testWidgets('системный жест «назад» закрывает карточку, экран остаётся', (
    tester,
  ) async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    // Системный «назад»: PopScope перехватывает — карточка закрыта,
    // маршрут '/' не покинут (аудит 5.7: пропуск — системный жест).
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.maybePop();
    await tester.pump(const Duration(milliseconds: 100));

    // Карточка закрыта (пропуск — системный жест, аудит 5.7)…
    expect(find.text(ru.obCardText), findsNothing);
    // …и pref выставлен, но приложение не покинулось.
    expect(find.text(ru.libraryTitle), findsOneWidget);
    expect(
      container.read(sharedPreferencesProvider).getBool('onboarding.card.done'),
      isTrue,
    );
  });

  testWidgets('закрытая карточка не возвращается на следующем запуске', (
    tester,
  ) async {
    final container = await makeContainer(cardDone: true);
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    expect(find.byType(OnboardingCard), findsNothing);
    expect(find.text(ru.libraryEmptyTitle), findsOneWidget);
  });

  testWidgets('чип «Как это работает» разворачивает анимацию приёма', (
    tester,
  ) async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    // До чипа сцена демо не отрисована (галочка скачивания отсутствует).
    expect(find.byIcon(Icons.check_circle_outline), findsNothing);
    await tester.tap(find.text(ru.obCardHow));
    await tester.pump(const Duration(milliseconds: 200));
    // Три сцены приёма: пилюля → папка → галочка.
    expect(find.byIcon(Icons.folder_open_outlined), findsWidgets);
    expect(find.byIcon(Icons.check_circle_outline), findsWidgets);
  });
}
