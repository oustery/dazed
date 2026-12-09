import 'dart:convert';
import 'dart:io';

import 'package:dazed/app/app.dart';
import 'package:dazed/core/network/network_status.dart';
import 'package:dazed/features/browser/data/folder_cache.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/features/library/data/library_transfer.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/l10n/strings.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers/fake_provider.dart';

/// R-25 (итерация «Продукт и совместимость»): интеграционные сценарии
/// на эмуляторе (CI-матрица API 24/28/31/34, R-05). Сценарии офлайн-
/// детерминированы: сеть провайдера подменена фейком, поэтому матрица не
/// зависит от доступности Яндекс.Диска/Облака Mail.ru из CI. Реальные
/// сетевые проверки (скачивание с провайдера, обновление) остаются в
/// ручном чек-листе релиза (docs/release-checklist.md).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDir;
  late SharedPreferences prefs;
  // Детерминированный язык: строковые ожидания ниже — английские.
  final en = Strings.resolve(AppLanguage.english, systemLocaleCode: 'en');

  setUp(() async {
    supportDir = await getApplicationSupportDirectory();
    prefs = await SharedPreferences.getInstance();
    await prefs.setString('app.language', 'english');
  });

  File libraryFile() => File('${supportDir.path}/library.json');

  Map<String, dynamic> fakeSource(String id, String title) => <String, dynamic>{
    'id': id,
    'provider': 'yandexDisk',
    'url': 'https://disk.yandex.ru/d/testpublic',
    'publicId': 'https://disk.yandex.ru/d/testpublic',
    'title': title,
    'note': '',
    'favorite': false,
    'addedAt': DateTime(2026, 1, 1).toIso8601String(),
    'isRootFile': false,
  };

  Future<ProviderContainer> makeContainer({
    bool failListing = false,
    Stream<NetStatus>? netStatus,
    LibraryFilePort? transferPort,
    File? cacheFile,
  }) async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryStoreProvider.overrideWithValue(
          LibraryStore(directory: supportDir),
        ),
        folderCacheProvider.overrideWithValue(
          FolderCache(file: cacheFile ?? File('${supportDir.path}/fc_default')),
        ),
        providerRegistryProvider.overrideWithValue(
          fakeRegistry(failListing: failListing),
        ),
        if (netStatus != null)
          networkStatusProvider.overrideWith((ref) => netStatus),
        if (transferPort != null)
          libraryFilePortProvider.overrideWithValue(transferPort),
      ],
    );
    return container;
  }

  Future<void> pumpApp(WidgetTester tester, ProviderContainer container) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DazedApp()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('S1: первый запуск — пустая библиотека, навигация работает', (
    tester,
  ) async {
    if (libraryFile().existsSync()) libraryFile().deleteSync();
    final container = await makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    // Пустая библиотека: заголовок и карточка первого запуска (волна 3).
    expect(find.text(en.libraryEmptyTitle), findsOneWidget);
    expect(find.text(en.obCardText), findsOneWidget);
    // FAB скрыт в пустом состоянии — один CTA, поле ссылки (аудит 6.8).
    expect(find.text(en.libraryEmptyCta), findsNothing);

    // Навигация: экран настроек и загрузок доступны с главного.
    await tester.tap(find.byTooltip(en.settingsTooltip));
    await tester.pumpAndSettle();
    expect(find.text(en.settingsTitle), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(en.downloadsTitle));
    await tester.pumpAndSettle();
    expect(find.text(en.downloadsEmptyTitle), findsOneWidget);
  });

  testWidgets('S2: добавление ссылки — валидация без сети', (tester) async {
    if (libraryFile().existsSync()) libraryFile().deleteSync();
    final container = await makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    // Волна 1/3: CTA — поле приёма ссылки на главном экране. Валидная
    // ссылка открывает экран добавления с предзаполнением.
    await tester.enterText(
      find.byType(TextField).first,
      'https://disk.yandex.ru/d/testpublic',
    );
    await tester.pump(const Duration(milliseconds: 400)); // дебаунс валидации
    await tester.tap(find.text(en.libLinkOpen));
    await tester.pumpAndSettle();
    expect(find.text(en.addTitle), findsOneWidget);

    // Невалидная ссылка: приложение обязано отклонить без сетевого запроса.
    await tester.enterText(find.byType(TextField).first, 'not a link at all');
    await tester.tap(find.text(en.addButton));
    await tester.pumpAndSettle();
    expect(find.textContaining(en.addInvalid), findsWidgets);
  });

  testWidgets('S3: библиотека переживает пересоздание приложения (R-22)', (
    tester,
  ) async {
    // Источник сохранён на диске, как реальным пользователем.
    await libraryFile().writeAsString(
      jsonEncode([fakeSource('src-s3', 'Integration Source')]),
    );

    // Первый запуск.
    final container1 = await makeContainer();
    await pumpApp(tester, container1);
    expect(find.text('Integration Source'), findsOneWidget);

    // Пересоздание движка (аналог пересоздания активности в multi-window
    // или при смене конфигурации, R-22): состояние восстанавливается из
    // хранилища, а не из памяти.
    container1.dispose();
    final container2 = await makeContainer();
    addTearDown(container2.dispose);
    await pumpApp(tester, container2);
    expect(find.text('Integration Source'), findsOneWidget);
  });

  testWidgets('S4: офлайн — папка открывается из снимка кеша (R-15)', (
    tester,
  ) async {
    await libraryFile().writeAsString(
      jsonEncode([fakeSource('src-s4', 'Offline Source')]),
    );

    // Снимок первой страницы, устаревший (TTL 10 минут прошёл): свежая
    // выдача невозможна, сеть недоступна — должен показаться снимок.
    final cacheFile = File('${supportDir.path}/fc_s4');
    final cache = FolderCache(
      file: cacheFile,
      ttl: const Duration(minutes: 10),
    );
    await cache.put(
      'src-s4|<root>|0|name|ascending',
      FolderCacheEntry(
        items: [
          const CloudItem(
            name: 'cached-photo.jpg',
            isFolder: false,
            identity: 'cached-photo.jpg',
          ),
        ],
        nextOffset: 1,
        hasMore: false,
        total: 1,
        cachedAt: DateTime.now().subtract(const Duration(minutes: 30)),
      ),
    );

    final container = await makeContainer(
      failListing: true,
      netStatus: Stream.value(NetStatus.offline),
      cacheFile: cacheFile,
    );
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    // Баннер офлайна на главном экране.
    expect(find.text(en.offlineBanner), findsOneWidget);

    // Открываем папку: показан сохранённый снимок с пометкой.
    await tester.tap(find.text('Offline Source'));
    await tester.pumpAndSettle();
    expect(find.text('cached-photo.jpg'), findsOneWidget);
    expect(find.text(en.offlineSnapshot), findsOneWidget);
  });

  testWidgets('S5: настройки — DoH и перенос библиотеки (R-17, R-24)', (
    tester,
  ) async {
    if (libraryFile().existsSync()) libraryFile().deleteSync();

    final saved = <String>[];
    final container = await makeContainer(transferPort: _FakePort(saved));
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    await tester.tap(find.byTooltip(en.settingsTooltip));
    await tester.pumpAndSettle();

    // Секция DoH видна; переключение пресета сохраняется в настройках.
    expect(find.text(en.dohLabel), findsOneWidget);
    await tester.tap(find.text('CF'));
    await tester.pumpAndSettle();
    expect(prefs.getString('network.doh'), 'cloudflare');

    // Экспорт: порт получил содержимое, пользователь увидел подтверждение.
    await tester.tap(find.text(en.exportLibrary));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    expect(find.text(en.exportSaved), findsOneWidget);

    // Импорт из валидного конверта: источник добавлен, подтверждение
    // содержит числа (дубликатов нет).
    await tester.tap(find.text(en.importLibrary));
    await tester.pumpAndSettle();
    expect(find.textContaining('1'), findsWidgets);
    expect(find.textContaining(en.importDone.split('{')[0]), findsOneWidget);
  });
}

/// Подменённый системный выбор файлов: без диалогов.
class _FakePort implements LibraryFilePort {
  _FakePort(this.saved);

  final List<String> saved;

  @override
  Future<String?> pickJson() async {
    // Валидный конверт экспорта с одним источником.
    return LibraryStore.encodeExport([
      LinkSource(
        id: 'src-import',
        provider: ProviderId.yandexDisk,
        url: 'https://disk.yandex.ru/d/testpublic',
        publicId: 'https://disk.yandex.ru/d/testpublic',
        title: 'Imported Source',
        note: '',
        favorite: false,
        addedAt: DateTime(2026, 1, 1),
        isRootFile: false,
      ),
    ]);
  }

  @override
  Future<bool> saveExport({
    required String fileName,
    required String content,
  }) async {
    saved.add(content);
    return true;
  }
}
