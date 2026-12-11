import 'package:dazed/app/app.dart';
import 'package:dazed/core/media/media_type.dart';
import 'package:dazed/core/network/cancellation.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/features/feed/application/feed_controller.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Фидбек 2026-12-10 (п.5): общая лента — слияние страниц источников,
/// fair-share пагинация, дедупликация, фильтры.

/// Источник с URL, который распознаёт реальный UrlGuard (детект →
/// провайдер по canHandle фейка).
LinkSource source(String id, ProviderId provider) {
  final url = provider == ProviderId.yandexDisk
      ? 'https://disk.yandex.ru/d/$id'
      : 'https://cloud.mail.ru/public/$id/$id';
  return LinkSource(
    id: id,
    provider: provider,
    url: url,
    publicId: id,
    title: 'Источник $id',
    note: '',
    favorite: false,
    addedAt: DateTime(2026, 1, 1),
    isRootFile: false,
  );
}

CloudItem item(String name, {bool isFolder = false, int? size}) =>
    CloudItem(name: name, isFolder: isFolder, identity: 'id/$name', size: size);

/// Фейковый провайдер с настраиваемым id и страницами по offset.
class _FakeProvider implements CloudProvider {
  _FakeProvider(this.providerId, this.pages);

  final ProviderId providerId;

  /// Страницы по 2 элемента: pages[i] — страница с offset = i * 2.
  final List<List<CloudItem>> pages;
  int listCalls = 0;

  @override
  ProviderId get id => providerId;

  @override
  String get displayName => 'fake';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pagination: true,
    serverSort: false,
    previews: false,
    streaming: false,
    passwordLinks: false,
    folderDownload: false,
    experimental: false,
  );

  @override
  bool canHandle(LinkTarget target) => target.provider == providerId;

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async => ResolvedLink(
    providerId: providerId,
    displayName: 'Папка',
    target: target,
    isRootFile: false,
  );

  @override
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  }) async {
    listCalls++;
    final pageIndex = offset ~/ 2;
    if (pageIndex >= pages.length) {
      return FolderPage(items: const [], hasMore: false, nextOffset: offset);
    }
    final page = pages[pageIndex];
    final next = offset + page.length;
    return FolderPage(
      items: page,
      hasMore: pageIndex + 1 < pages.length,
      nextOffset: next,
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async => 'https://example.com/file';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FeedMerger (чистые операции)', () {
    test('слияние: сортировка по имени, папки впереди', () {
      final pages = {
        source('a', ProviderId.yandexDisk): [
          item('b.mkv'),
          item('Папка', isFolder: true),
        ],
        source('b', ProviderId.mailCloud): [item('a.mp4'), item('читай.txt')],
      };
      final merged = FeedMerger.merge(pages);
      expect(merged.map((i) => i.item.name), [
        'Папка',
        'a.mp4',
        'b.mkv',
        'читай.txt',
      ]);
    });

    test('дедупликация между страницами одного источника', () {
      final pages = {
        source('a', ProviderId.yandexDisk): [item('x')],
      };
      final first = FeedMerger.merge(pages);
      final second = FeedMerger.merge({
        ...pages,
        source('a', ProviderId.yandexDisk): [item('x'), item('y')],
      });
      expect(
        second.map((i) => i.identity),
        containsAll(first.map((i) => i.identity)),
      );
      expect(second.length, 2);
    });

    test('фильтры: провайдер, тип, поиск (нормализация регистра)', () {
      final srcY = source('y', ProviderId.yandexDisk);
      final srcM = source('m', ProviderId.mailCloud);
      final feed = FeedMerger.merge({
        srcY: [item('Фильм.mp4')],
        srcM: [item('photo.JPG'), item('песня.mp3')],
      });
      final byProvider = feed
          .where(
            (i) => FeedMerger.matches(
              i,
              FeedFilters(provider: ProviderId.yandexDisk),
            ),
          )
          .toList();
      expect(byProvider.map((i) => i.source.id), ['y']);
      final video = feed
          .where(
            (i) => FeedMerger.matches(i, FeedFilters(kind: MediaKind.video)),
          )
          .toList();
      expect(video.map((i) => i.item.name), ['Фильм.mp4']);
      final query = feed
          .where(
            (i) => FeedMerger.matches(i, const FeedFilters(query: 'ПЕСНЯ')),
          )
          .toList();
      expect(query.map((i) => i.item.name), ['песня.mp3']);
    });
  });

  test('контроллер: первый шаг fair-share и loadMore', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final yandex = _FakeProvider(ProviderId.yandexDisk, [
      [item('a.mp4'), item('b.mp4')],
      [item('c.mp4')],
    ]);
    final mail = _FakeProvider(ProviderId.mailCloud, [
      [item('e.jpg'), item('f.jpg')],
    ]);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        providerRegistryProvider.overrideWithValue(
          ProviderRegistry(providers: [yandex, mail]),
        ),
        libraryControllerProvider.overrideWith(
          () => _FakeLibraryController([
            source('ysrc', ProviderId.yandexDisk),
            source('msrc', ProviderId.mailCloud),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(libraryControllerProvider.future);

    // Ресолвы идут по URL источников; фейк отвечает по провайдеру.
    final sub = container.listen(feedControllerProvider, (_, _) {});
    await container.read(feedControllerProvider.future);
    final state = container.read(feedControllerProvider).value!;
    expect(state.sourceCount, 2);
    // Первый шаг: страница Y (a, b) + страница M (e, f) → 4 элемента.
    expect(state.items.map((i) => i.item.name), [
      'a.mp4',
      'b.mp4',
      'e.jpg',
      'f.jpg',
    ]);
    expect(state.hasMore, isTrue);

    await container.read(feedControllerProvider.notifier).loadMore();
    final after = container.read(feedControllerProvider).value!;
    expect(after.items.map((i) => i.item.name), [
      'a.mp4',
      'b.mp4',
      'c.mp4',
      'e.jpg',
      'f.jpg',
    ]);
    expect(after.hasMore, isFalse, reason: 'Y исчерпан, M исчерпан');
    sub.close();
  });

  test('контроллер: дедупликация при повторной странице источника', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    // Обе «страницы» содержат один и тот же элемент (стык страниц).
    final yandex = _FakeProvider(ProviderId.yandexDisk, [
      [item('a.mp4'), item('b.mp4')],
      [item('b.mp4'), item('c.mp4')],
    ]);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        providerRegistryProvider.overrideWithValue(
          ProviderRegistry(providers: [yandex]),
        ),
        libraryControllerProvider.overrideWith(
          () => _FakeLibraryController([source('ysrc', ProviderId.yandexDisk)]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(libraryControllerProvider.future);
    final sub = container.listen(feedControllerProvider, (_, _) {});
    await container.read(feedControllerProvider.future);
    await container.read(feedControllerProvider.notifier).loadMore();
    final state = container.read(feedControllerProvider).value!;
    expect(state.items.map((i) => i.item.name), ['a.mp4', 'b.mp4', 'c.mp4']);
    sub.close();
  });
}
