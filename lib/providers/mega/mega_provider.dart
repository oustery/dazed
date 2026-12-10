import '../../../core/errors/app_error.dart';
import '../../../core/network/cancellation.dart';
import '../../../core/security/url_guard.dart';
import '../../../providers/contract/cloud_provider.dart';
import 'mega_api.dart';
import 'mega_crypto.dart';

/// Провайдер Mega.nz (фидбек 2026-12-10, п.6, v0.1.28 v1 — только файлы).
///
/// Модель интеграции: публичная файловая ссылка — «корневой файл»
/// (isRootFile=true), экран папки показывает единственный элемент,
/// скачивание идёт через resolveDownloadUrl + transformDownload
/// (AES-CBC расшифровка на лету, resumable=false: CBC-поток нельзя
/// продолжить с середины — пауза/обрыв означает загрузку с нуля).
///
/// ОГРАНИЧЕНИЯ v1: папки не поддерживаются (нужны ключи шаринга дерева
/// узлов — v2); MAC-верификация содержимого не выполняется (HTTPS only);
/// живая проверка на реальных ссылках — NEEDS_DEVICE, в CI — фейковый
/// MegaApi + round-trip крипто-тесты.
class MegaProvider extends CloudProvider {
  MegaProvider({MegaApi? api}) : _api = api ?? MegaApi();

  final MegaApi _api;

  @override
  ProviderId get id => ProviderId.mega;

  @override
  String get displayName => 'Mega.nz';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pagination: false,
    serverSort: false,
    previews: false,
    streaming: false,
    passwordLinks: false,
    folderDownload: false,
    experimental: true,
    resumable: false,
  );

  @override
  bool canHandle(LinkTarget target) => target.provider == ProviderId.mega;

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async {
    if (target.kind != LinkKind.file) {
      // Папки не поддерживаются v1 (гвард v1 их и не распознаёт —
      // проверка здесь как страховка от будущих изменений гварда).
      throw const InvalidLinkError('mega-folder-unsupported');
    }
    final parsed = _parseTarget(target);
    final meta = await _api.fileMeta(parsed.handle);
    final keys = MegaCrypto.parseKey(parsed.key);
    if (keys == null) {
      throw const InvalidLinkError('mega-key-invalid');
    }
    final name = await MegaCrypto.decryptAttributes(
      key: keys.key,
      iv: keys.iv,
      atBase64: meta.at,
    );
    return ResolvedLink(
      providerId: ProviderId.mega,
      displayName: name ?? 'mega-${parsed.handle}',
      target: target,
      isRootFile: true,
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
    // Файловая ссылка — корневой файл: FolderScreen показывает единственный
    // элемент сам, listFolder в этом потоке не вызывается. Возвращаем
    // пустую страницу как безопасный контракт.
    return FolderPage(items: const [], hasMore: false, nextOffset: offset);
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async {
    final parsed = _parseTarget(link.target);
    return _api.downloadUrl(parsed.handle);
  }

  @override
  Stream<List<int>> transformDownload(
    ResolvedLink link,
    Stream<List<int>> raw,
  ) {
    final parsed = _parseTarget(link.target);
    final keys = MegaCrypto.parseKey(parsed.key);
    if (keys == null) {
      return Stream.error(const IntegrityError('mega-key-invalid'));
    }
    return MegaCrypto.decryptStream(raw, key: keys.key, iv: keys.iv);
  }

  ({String handle, String key}) _parseTarget(LinkTarget target) {
    final parts = target.publicId.split('#');
    if (parts.length != 2) {
      throw const InvalidLinkError('mega-link-invalid');
    }
    return (handle: parts[0], key: parts[1]);
  }
}
