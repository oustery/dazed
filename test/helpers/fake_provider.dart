import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/cancellation.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/registry.dart';

/// Фейковый провайдер для тестов и интеграционных сценариев (R-25):
/// без сети — resolve/listFolder отвечают мгновенно из предзаданных данных.
/// [failListing] имитирует недоступную сеть (офлайн-сценарий R-15).
class FakeCloudProvider extends CloudProvider {
  FakeCloudProvider({this.failListing = false, this.failResolve = false});

  final bool failListing;
  final bool failResolve;

  @override
  ProviderId get id => ProviderId.yandexDisk;

  @override
  String get displayName => 'Fake';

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
  bool canHandle(LinkTarget target) => true;

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async {
    if (failResolve) throw const NetworkError('fake-resolve-failed');
    return ResolvedLink(
      providerId: ProviderId.yandexDisk,
      displayName: 'Fake Folder',
      target: target,
      isRootFile: false,
    );
  }

  @override
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    if (failListing) throw const NetworkError('fake-listing-failed');
    if (offset > 0) {
      return FolderPage(items: const [], hasMore: false, nextOffset: offset);
    }
    return const FolderPage(
      items: [
        CloudItem(
          name: 'alpha.txt',
          isFolder: false,
          identity: 'alpha.txt',
          size: 1024,
        ),
        CloudItem(name: 'subdir', isFolder: true, identity: 'subdir'),
      ],
      hasMore: false,
      nextOffset: 2,
      total: 2,
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async => 'https://fake.invalid/download';
}

/// Реестр с фейковым провайдером: detect() по-прежнему UrlGuard (ссылка
/// обязана выглядеть легальной), а сеть подменена фейком.
ProviderRegistry fakeRegistry({bool failListing = false}) =>
    ProviderRegistry(providers: [FakeCloudProvider(failListing: failListing)]);
