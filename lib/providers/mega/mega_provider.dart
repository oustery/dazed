import 'dart:async';
import 'dart:typed_data';

import '../../../core/errors/app_error.dart';
import '../../../core/network/cancellation.dart';
import '../../../core/security/url_guard.dart';
import '../../../providers/contract/cloud_provider.dart';
import 'mega_api.dart';
import 'mega_crypto.dart';

/// Провайдер Mega.nz — v0.1.30 (Mega v2, фидбек п.6).
///
/// Модель интеграции:
/// - файловая ссылка — «корневой файл» (isRootFile=true): экран папки
///   показывает единственный элемент; ключи и MAC — из фрагмента
///   ссылки, размер — из метаданных;
/// - папочная ссылка — полноценное дерево: листинг расшифровывается
///   share-ключом, навигация по под-папкам, скачивание любого файла
///   (a:'g', n:<узел>); кэш листинга хранит ключи узлов для
///   расшифровки потока; при потере кэша листинг выполняется заново.
///
/// Скачивание: временный URL CDN (*.storage.mega.nz) + потоковая
/// расшифровка CTR на лету. CTR возобновляем: докачка через Range
/// смещает счётчик; MAC-верификация целого файла выполняется при
/// полной загрузке с нуля (при докачке цепочка от начала недоступна —
/// целостность обеспечивается транспортом).
class MegaProvider extends CloudProvider {
  MegaProvider({MegaApi? api}) : _api = api ?? MegaApi();

  final MegaApi _api;

  /// Кэш листингов папок: ключ = publicId ('<хендл>#<shareKey>').
  final Map<String, _FolderCache> _folderCaches = {};

  /// Метаданные корневых файлов: ключ = publicId.
  final Map<String, _RootFileMeta> _rootFiles = {};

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
    resumable: true,
  );

  @override
  bool canHandle(LinkTarget target) => target.provider == ProviderId.mega;

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async {
    final parts = _splitPublicId(target);
    if (target.kind == LinkKind.file) {
      final keys = MegaCrypto.parseFileKeyFragment(parts.key);
      if (keys == null) {
        throw const InvalidLinkError('mega-key-invalid');
      }
      final meta = await _api.fileMeta(parts.handle);
      final name = MegaCrypto.decryptAttributes(
        aesKey: keys.aesKey,
        atBase64: meta.at,
      );
      _rootFiles[target.publicId] = _RootFileMeta(sizeBytes: meta.sizeBytes);
      return ResolvedLink(
        providerId: ProviderId.mega,
        displayName: name ?? 'mega-${parts.handle}',
        target: target,
        isRootFile: true,
      );
    }
    final cache = await _ensureFolder(parts);
    final root = cache.root;
    return ResolvedLink(
      providerId: ProviderId.mega,
      displayName: root?.name ?? 'mega-${parts.handle}',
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
    if (link.isRootFile) {
      // Файловая ссылка — корневой файл: FolderScreen показывает
      // единственный элемент сам; безопасный контракт — пустая страница.
      return FolderPage(items: const [], hasMore: false, nextOffset: offset);
    }
    cancelToken?.throwIfCancelled();
    final parts = _splitPublicId(link.target);
    final cache = await _ensureFolder(parts);
    final parentId = itemIdentity ?? cache.rootHandle;
    final children = cache.childrenOf(parentId);
    final page = children
        .skip(offset)
        .take(limit)
        .map(
          (n) => CloudItem(
            name: n.name ?? n.handle,
            isFolder: !n.isFile,
            identity: n.handle,
            size: n.isFile ? n.sizeBytes : null,
            modified: n.modified,
            canDownload: n.isFile,
          ),
        )
        .toList(growable: false);
    final next = offset + page.length;
    return FolderPage(
      items: page,
      hasMore: next < children.length,
      nextOffset: next,
      total: children.length,
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async {
    final parts = _splitPublicId(link.target);
    if (link.isRootFile) {
      return _api.downloadUrl(parts.handle);
    }
    final cache = await _ensureFolder(parts);
    final node = cache.nodes[identity];
    if (node == null || !node.isFile) {
      throw const InvalidLinkError('mega-node-unknown');
    }
    return _api.folderFileUrl(node.handle, parts.handle);
  }

  @override
  Stream<List<int>> transformDownload(
    ResolvedLink link,
    Stream<List<int>> raw, {
    int byteOffset = 0,
    String? identity,
  }) {
    final parts = _splitPublicId(link.target);
    ({Uint8List aesKey, Uint8List nonce, Uint8List expectedMac})? keys;
    int? size;
    if (link.isRootFile) {
      keys = MegaCrypto.parseFileKeyFragment(parts.key);
      size = _rootFiles[link.target.publicId]?.sizeBytes;
    } else {
      final cache = _folderCaches[link.target.publicId];
      final node = identity == null ? null : cache?.nodes[identity];
      if (cache != null && node != null && node.isFile) {
        final share = MegaCrypto.parseShareKeyFragment(parts.key);
        final b64 = node.keyB64 == null
            ? null
            : MegaCrypto.decodeB64Url(node.keyB64!);
        if (share != null && b64 != null) {
          final rawKey = MegaCrypto.decryptNodeKey(share, b64);
          keys = MegaCrypto.fileKeyFromRaw(rawKey);
          size = node.sizeBytes;
        }
      }
    }
    if (keys == null) {
      return Stream.error(const IntegrityError('mega-key-unavailable'));
    }
    return MegaCrypto.decryptStream(
      raw,
      aesKey: keys.aesKey,
      nonce: keys.nonce,
      byteOffset: byteOffset,
      sizeBytes: size,
      expectedMac: byteOffset == 0 ? keys.expectedMac : null,
    );
  }

  /// Загрузить (или перезагрузить) листинг папки.
  Future<_FolderCache> _ensureFolder(
    ({String handle, String key}) parts,
  ) async {
    final shareKey = MegaCrypto.parseShareKeyFragment(parts.key);
    if (shareKey == null) {
      throw const InvalidLinkError('mega-key-invalid');
    }
    final nodes = await _api.folderListing(parts.handle);
    if (nodes.isEmpty) {
      throw const NotFoundError('mega-folder-empty');
    }
    final cache = _FolderCache.build(
      shareKey: shareKey,
      nodes: nodes,
      rootHandle: parts.handle,
    );
    _folderCaches['${parts.handle}#${parts.key}'] = cache;
    return cache;
  }

  ({String handle, String key}) _splitPublicId(LinkTarget target) {
    final parts = target.publicId.split('#');
    if (parts.length != 2) {
      throw const InvalidLinkError('mega-link-invalid');
    }
    return (handle: parts[0], key: parts[1]);
  }

  void close() => _api.close();
}

class _RootFileMeta {
  const _RootFileMeta({required this.sizeBytes});

  final int sizeBytes;
}

class _FolderCache {
  _FolderCache({
    required this.shareKey,
    required this.nodes,
    required this.rootHandle,
  });

  final Uint8List shareKey;
  final Map<String, _FolderNode> nodes;
  final String rootHandle;

  late final List<_FolderNode> _index = nodes.values.toList(growable: false);

  _FolderNode? get root => nodes[rootHandle];

  List<_FolderNode> childrenOf(String handle) =>
      _index.where((n) => n.parent == handle).toList(growable: false);

  static _FolderCache build({
    required Uint8List shareKey,
    required List<MegaNode> nodes,
    required String rootHandle,
  }) {
    final built = <String, _FolderNode>{};
    for (final raw in nodes) {
      Uint8List? keyBytes;
      String? name;
      if (raw.keyB64 != null) {
        final b64 = MegaCrypto.decodeB64Url(raw.keyB64!);
        if (b64 != null) {
          keyBytes = MegaCrypto.decryptNodeKey(shareKey, b64);
        }
      }
      if (raw.attrB64 != null && keyBytes != null) {
        if (raw.isFile && keyBytes.length == 32) {
          final keys = MegaCrypto.fileKeyFromRaw(keyBytes);
          name = MegaCrypto.decryptAttributes(
            aesKey: keys.aesKey,
            atBase64: raw.attrB64!,
          );
        } else if (!raw.isFile && keyBytes.length >= 16) {
          name = MegaCrypto.decryptAttributes(
            aesKey: Uint8List.sublistView(keyBytes, 0, 16),
            atBase64: raw.attrB64!,
          );
        }
      }
      built[raw.handle] = _FolderNode(
        handle: raw.handle,
        isFile: raw.isFile,
        parent: raw.parent,
        sizeBytes: raw.sizeBytes,
        modified: raw.modified,
        name: name,
        rawKey: keyBytes,
      );
    }
    // Корень дерева: узел, чей родитель отсутствует среди узлов
    // (родитель корневого узла шаринга лежит вне дерева).
    var root = built.values
        .where((n) => n.parent == null || !built.containsKey(n.parent))
        .toList(growable: false);
    if (root.isEmpty) {
      root = built.values.take(1).toList(growable: false);
    }
    return _FolderCache(
      shareKey: shareKey,
      nodes: built,
      rootHandle: root.first.handle,
    );
  }
}

class _FolderNode {
  const _FolderNode({
    required this.handle,
    required this.isFile,
    required this.parent,
    required this.sizeBytes,
    required this.modified,
    required this.name,
    required this.rawKey,
  });

  final String handle;
  final bool isFile;
  final String? parent;
  final int? sizeBytes;
  final DateTime? modified;
  final String? name;

  /// Расшифрованный ключ узла (32 байта у файлов, 16 у папок).
  final Uint8List? rawKey;
}
