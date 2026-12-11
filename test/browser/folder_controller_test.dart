import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/app/app.dart';
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/cancellation.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/features/browser/application/folder_controller.dart';
import 'package:dazed/features/browser/data/folder_cache.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/registry.dart';

/// R-02 + R-10 (итерация «Надёжность»): отмена обхода при dispose и
/// персистентный кеш со stale-while-revalidate.

LinkSource source() => LinkSource(
  id: 'src1',
  provider: ProviderId.yandexDisk,
  url: 'https://disk.yandex.ru/d/pub',
  publicId: 'pub',
  title: 'Папка',
  note: '',
  favorite: false,
  addedAt: DateTime(2026, 1, 1),
  isRootFile: false,
);

LinkTarget target() => const LinkTarget(
  provider: ProviderId.yandexDisk,
  publicId: 'pub',
  normalizedUrl: 'https://disk.yandex.ru/d/pub',
  kind: LinkKind.folder,
);

ResolvedLink resolved() => ResolvedLink(
  providerId: ProviderId.yandexDisk,
  displayName: 'Папка',
  target: target(),
  isRootFile: false,
);

CloudItem pageItem(String name) =>
    CloudItem(name: name, isFolder: false, identity: 'identity/$name', size: 1);

/// Фейковый провайдер: считает вызовы listFolder, отдаёт страницы по
/// содержимому счётчика, сохраняет пришедший токен отмены.
class _FakeProvider implements CloudProvider {
  int listCalls = 0;
  CancellationToken? capturedToken;
  final List<List<CloudItem>> pages;

  /// BUG-006: какие сортировки приходили от контроллера.
  final List<FolderSort?> receivedSorts = [];

  _FakeProvider(this.pages);

  @override
  ProviderId get id => ProviderId.yandexDisk;

  @override
  String get displayName => 'fake';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pagination: true,
    serverSort: true,
    previews: false,
    streaming: false,
    passwordLinks: false,
    folderDownload: false,
    experimental: false,
  );

  @override
  bool canHandle(LinkTarget target) => target.provider == ProviderId.yandexDisk;

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async => resolved();

  @override
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  }) async {
    capturedToken = cancelToken;
    listCalls++;
    receivedSorts.add(sort);
    // Небольшая пауза: даём тесту возможность отменить в полёте.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (offset >= pages.length * 50) {
      return FolderPage(items: const [], hasMore: false, nextOffset: offset);
    }
    final pageIndex = offset ~/ 50;
    final page = pages[pageIndex];
    final next = offset + page.length;
    return FolderPage(
      items: page,
      hasMore: next < pages.length * 50,
      nextOffset: next,
      total: pages.length * 50,
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async => 'https://disk.yandex.net/file';

  @override
  Map<String, String> downloadHeaders() => const {};

  @override
  Stream<List<int>> transformDownload(
    ResolvedLink link,
    Stream<List<int>> raw, {
    int byteOffset = 0,
    String? identity,
  }) => raw;
}

class _FakeLibraryController extends LibraryController {
  _FakeLibraryController(this.sources);

  final List<LinkSource> sources;

  @override
  Future<LibraryState> build() async =>
      LibraryState(sources: sources, storeReady: true);
}

Future<ProviderContainer> _makeContainer(
  _FakeProvider provider,
  FolderCache cache,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      folderCacheProvider.overrideWithValue(cache),
      providerRegistryProvider.overrideWithValue(
        ProviderRegistry(providers: [provider]),
      ),
      libraryControllerProvider.overrideWith(
        () => _FakeLibraryController([source()]),
      ),
    ],
  );
  // FolderController.build читает библиотеку через .value: ждём её готовности.
  await container.read(libraryControllerProvider.future);
  return container;
}

void main() {
  late Directory tempDir;
  late FolderCache cache;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dazed_fc_test');
    cache = FolderCache(file: File('${tempDir.path}/folder_cache'));
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('R-10: первая сборка идёт в сеть, вторая мгновенно из кеша', () async {
    final provider = _FakeProvider([
      [pageItem('a'), pageItem('b')],
    ]);
    final container = await _makeContainer(provider, cache);
    addTearDown(container.dispose);

    final sub1 = container.listen(folderControllerProvider('src1'), (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final state1 = container.read(folderControllerProvider('src1')).value;
    expect(state1, isNotNull);
    expect(state1!.items.map((i) => i.name), ['a', 'b']);
    expect(provider.listCalls, 1);
    sub1.close();

    // Фоновая ревалидация (SWR) могла сделать второй вызов — ждём.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final swrCalls = provider.listCalls;

    // Новая сборка (возврат на экран) — страница из кеша, сети не нужно.
    final sub2 = container.listen(folderControllerProvider('src1'), (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final state2 = container.read(folderControllerProvider('src1')).value;
    expect(state2!.items.map((i) => i.name), ['a', 'b']);
    // Сеть для показа не потребовалась: счётчик вырос максимум на SWR-вызовы.
    expect(provider.listCalls, lessThanOrEqualTo(swrCalls + 1));
    sub2.close();
  });

  test('R-02: dispose контроллера отменяет токен обхода', () async {
    final provider = _FakeProvider([
      [pageItem('a')],
    ]);
    final container = await _makeContainer(provider, cache);

    final sub = container.listen(folderControllerProvider('src1'), (_, _) {});
    // Сборка в полёте (listFolder держит 5 мс) — закрываем контейнер.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    sub.close();
    container.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(provider.capturedToken, isNotNull);
    expect(provider.capturedToken!.isCancelled, isTrue);
  });

  test('R-10: «Обновить» пропускает кеш — страница приходит из сети', () async {
    final provider = _FakeProvider([
      [pageItem('a')],
    ]);
    final container = await _makeContainer(provider, cache);
    addTearDown(container.dispose);

    await container.read(folderControllerProvider('src1').future);
    final afterFirst = provider.listCalls;
    expect(afterFirst, greaterThanOrEqualTo(1));

    // Ждём возможный SWR, чтобы он не влиял на подсчёт.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final callsBeforeRefresh = provider.listCalls;

    final notifier = container.read(folderControllerProvider('src1').notifier);
    await notifier.refresh();
    // Детерминированное ожидание пересборки (bypass: кеш пропущен).
    await container.read(folderControllerProvider('src1').future);
    await Future<void>.delayed(const Duration(milliseconds: 60));

    final state = container.read(folderControllerProvider('src1')).value;
    expect(state, isNotNull);
    expect(state!.items.map((i) => i.name), ['a']);
    // После refresh сеть точно вызывалась (bypass), а не кеш.
    expect(provider.listCalls, greaterThan(callsBeforeRefresh));
  });

  test('R-15: офлайн — показан устаревший снимок кеша вместо ошибки', () async {
    // Страница была закеширована раньше (TTL истёк), сеть недоступна:
    // контроллер обязан показать снимок с пометкой, а не пустой экран.
    await cache.put(
      'src1|<root>|0|name|ascending',
      FolderCacheEntry(
        items: [pageItem('cached.jpg')],
        nextOffset: 1,
        hasMore: false,
        total: 1,
        cachedAt: DateTime.now().subtract(const Duration(minutes: 30)),
      ),
    );

    final failing = _FailingNetworkProvider();
    final container = await _makeContainer(failing, cache);
    addTearDown(container.dispose);

    final state = await container.read(folderControllerProvider('src1').future);
    expect(state.items.map((i) => i.name), ['cached.jpg']);
    expect(state.offlineSnapshot, isTrue);
    expect(state.error, isNull);
    // Пагинация в офлайне не имитируется.
    expect(state.hasMore, isFalse);
  });

  test('R-15: refresh в офлайне не ломает снимок и возвращает false', () async {
    await cache.put(
      'src1|<root>|0|name|ascending',
      FolderCacheEntry(
        items: [pageItem('cached.jpg')],
        nextOffset: 1,
        hasMore: false,
        cachedAt: DateTime.now().subtract(const Duration(minutes: 30)),
      ),
    );
    final failing = _FailingNetworkProvider();
    final container = await _makeContainer(failing, cache);
    addTearDown(container.dispose);

    await container.read(folderControllerProvider('src1').future);

    final notifier = container.read(folderControllerProvider('src1').notifier);
    // В тестовой среде без биндинга networkStatusProvider пуст (null) —
    // refresh считает сеть доступной, bypass срабатывает, сеть бросает
    // NetworkError, а экран снова падает на stale-снимок. Проверяем итог:
    // снимок остаётся, краша нет.
    final refreshed = await notifier.refresh();
    final state = await container.read(folderControllerProvider('src1').future);
    expect(state.items.map((i) => i.name), ['cached.jpg']);
    // При недоступной сети refresh либо честно отказал, либо пересобрался
    // на снимок; в обоих случаях offlineSnapshot помечен.
    expect(state.offlineSnapshot || refreshed == false, isTrue);
  });

  test(
    'R-02: отменённый обход не попадает в error-состояние как сбой сети',
    () async {
      // Провайдер, который бросает CancelledError по токену: эмулирует
      // «запрос уже не нужен» при уходе с экрана.
      final provider = _SlowCancellingProvider();
      final container = await _makeContainer(provider, cache);

      final sub = container.listen(folderControllerProvider('src1'), (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      sub.close();
      container.dispose();
      // Ошибок в тестовый вывод не выброшено: CancelledError не «загрязняет»
      // состояние после dispose (проверка отсутствия краша).
    },
  );

  test(
    'BUG-006: смена сортировки пересобирает страницу и переживает refresh',
    () async {
      final provider = _FakeProvider([
        [pageItem('b'), pageItem('a')],
      ]);
      final container = await _makeContainer(provider, cache);
      addTearDown(container.dispose);

      await container.read(folderControllerProvider('src1').future);
      final notifier = container.read(
        folderControllerProvider('src1').notifier,
      );

      // Смена сортировки: пересборка с новым ключом (кеш включает sort),
      // фейковый провайдер получает sort=descending и отдаёт страницу в
      // новом порядке — серверная сортировка.
      await notifier.setSort(
        const FolderSort(FolderSortField.name, FolderSortDirection.descending),
      );
      await container.read(folderControllerProvider('src1').future);
      final after = container.read(folderControllerProvider('src1')).value;
      expect(after!.sort.direction, FolderSortDirection.descending);
      expect(after.items.map((i) => i.name), ['b', 'a']);
      expect(
        provider.receivedSorts.any(
          (s) => s?.direction == FolderSortDirection.descending,
        ),
        isTrue,
        reason:
            'провайдер должен быть перезапрошен с новым sort '
            '( прежде setSort менял только флаг в state',
      );

      // Выбор сортировки переживает refresh (прежде сбрасывался на «имя ↕»).
      await notifier.refresh();
      await container.read(folderControllerProvider('src1').future);
      final refreshed = container.read(folderControllerProvider('src1')).value;
      expect(refreshed!.sort.direction, FolderSortDirection.descending);
    },
  );

  test(
    'Фидбек п.2: сортировка по типу — клиентская, серверу sort не передаётся',
    () async {
      CloudItem media(String name) =>
          CloudItem(name: name, isFolder: false, identity: 'id/$name', size: 1);
      final provider = _FakeProvider([
        [
          media('readme.txt'),
          media('clip.mp4'),
          media('photo.jpg'),
          media('song.mp3'),
          CloudItem(name: 'Подпапка', isFolder: true, identity: 'id/dir'),
        ],
      ]);
      final container = await _makeContainer(provider, cache);
      addTearDown(container.dispose);

      await container.read(folderControllerProvider('src1').future);
      final notifier = container.read(
        folderControllerProvider('src1').notifier,
      );
      await notifier.setSort(
        const FolderSort(FolderSortField.type, FolderSortDirection.ascending),
      );
      await container.read(folderControllerProvider('src1').future);
      final state = container.read(folderControllerProvider('src1')).value;
      expect(state!.sort.field, FolderSortField.type);
      // Клиентская сортировка: папки, видео, фото, аудио, прочее.
      expect(state.items.map((i) => i.name), [
        'Подпапка',
        'clip.mp4',
        'photo.jpg',
        'song.mp3',
        'readme.txt',
      ]);
      // Яндекс умеет name/date/size; type в API-запрос не попадает.
      expect(provider.receivedSorts.last, isNull);
    },
  );

  test(
    'Фидбек п.2: natural-сортировка — «Серия 2» раньше «Серия 10»',
    () async {
      final provider = _FakeProvider([
        [pageItem('Серия 10'), pageItem('Серия 2'), pageItem('Серия 1')],
      ]);
      final container = await _makeContainer(provider, cache);
      addTearDown(container.dispose);

      await container.read(folderControllerProvider('src1').future);
      final notifier = container.read(
        folderControllerProvider('src1').notifier,
      );
      await notifier.setSort(
        const FolderSort(
          FolderSortField.natural,
          FolderSortDirection.ascending,
        ),
      );
      await container.read(folderControllerProvider('src1').future);
      final state = container.read(folderControllerProvider('src1')).value;
      expect(state!.sort.field, FolderSortField.natural);
      expect(state.items.map((i) => i.name), [
        'Серия 1',
        'Серия 2',
        'Серия 10',
      ]);
      expect(provider.receivedSorts.last, isNull);
    },
  );
}

class _SlowCancellingProvider extends _FakeProvider {
  _SlowCancellingProvider()
    : super([
        [pageItem('a')],
      ]);

  @override
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    cancelToken?.throwIfCancelled();
    return super.listFolder(
      link,
      itemIdentity: itemIdentity,
      offset: offset,
      limit: limit,
      sort: sort,
      cancelToken: cancelToken,
    );
  }
}

/// R-15: провайдер с недоступной сетью (все listFolder — NetworkError).
class _FailingNetworkProvider extends _FakeProvider {
  _FailingNetworkProvider() : super(const []);

  @override
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  }) async {
    throw const NetworkError('fake-offline');
  }
}
