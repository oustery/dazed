import 'dart:async';
import 'dart:io';

import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/features/browser/application/folder_controller.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCloud implements CloudProvider {
  FakeCloud(this.serverSort);
  final bool serverSort;
  final calls = <(int, FolderSort?)>[];
  Completer<FolderPage>? pending;
  @override
  ProviderId get id => ProviderId.yandexDisk;
  @override
  String get displayName => 'fake';
  @override
  ProviderCapabilities get capabilities => ProviderCapabilities(
    pagination: true,
    serverSort: serverSort,
    previews: false,
    streaming: false,
    passwordLinks: false,
    folderDownload: false,
    experimental: false,
  );
  @override
  bool canHandle(LinkTarget target) => true;
  @override
  Future<ResolvedLink> resolve(LinkTarget target) async => ResolvedLink(
    providerId: id,
    displayName: 'Folder',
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
  }) async {
    calls.add((offset, sort));
    if (offset > 0 && pending != null) return pending!.future;
    return FolderPage(
      items: const [
        CloudItem(name: 'b', isFolder: false, identity: 'b', size: 10),
        CloudItem(name: 'a', isFolder: false, identity: 'a', size: 1),
      ],
      hasMore: true,
      nextOffset: 2,
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async => '';
  @override
  Map<String, String> downloadHeaders() => {};
}

void main() {
  late Directory dir;
  late LibraryStore store;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('folder-test');
    store = LibraryStore(directory: dir);
    await store.save([
      LinkSource(
        id: 'one',
        provider: ProviderId.yandexDisk,
        url: 'https://disk.yandex.ru/d/abcdefgh',
        publicId: 'x',
        title: 'Folder',
        note: '',
        favorite: false,
        addedAt: DateTime.now(),
        isRootFile: false,
      ),
    ]);
  });
  tearDown(() async => dir.delete(recursive: true));

  Future<ProviderContainer> containerFor(FakeCloud cloud) async {
    final container = ProviderContainer(
      overrides: [
        libraryStoreProvider.overrideWithValue(store),
        providerRegistryProvider.overrideWithValue(
          ProviderRegistry(providers: [cloud]),
        ),
      ],
    );
    await container.read(libraryControllerProvider.future);
    await container.read(folderControllerProvider('one').future);
    return container;
  }

  test('server sort reloads from offset zero with new sort', () async {
    final cloud = FakeCloud(true);
    final container = await containerFor(cloud);
    addTearDown(container.dispose);
    final notifier = container.read(folderControllerProvider('one').notifier);
    const sort = FolderSort(
      FolderSortField.size,
      FolderSortDirection.descending,
    );
    await notifier.setSort(sort);
    expect(cloud.calls.last.$1, 0);
    expect(cloud.calls.last.$2, same(sort));
    expect(container.read(folderControllerProvider('one')).value!.offset, 2);
  });

  test('local sort applies immediately and ignores stale page', () async {
    final cloud = FakeCloud(false)..pending = Completer<FolderPage>();
    final container = await containerFor(cloud);
    addTearDown(container.dispose);
    final notifier = container.read(folderControllerProvider('one').notifier);
    final loading = notifier.loadMore();
    await notifier.setSort(
      const FolderSort(FolderSortField.size, FolderSortDirection.descending),
    );
    cloud.pending!.complete(
      const FolderPage(
        items: [CloudItem(name: 'old', isFolder: false, identity: 'old')],
        hasMore: false,
        nextOffset: 3,
      ),
    );
    await loading;
    final state = container.read(folderControllerProvider('one')).value!;
    expect(state.items.map((e) => e.name), ['b', 'a']);
    expect(state.offset, 2);
    expect(state.hasMore, isTrue);
    expect(state.loadingMore, isFalse);
  });
}
