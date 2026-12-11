import '../../core/errors/app_error.dart';
import '../../core/log/log_service.dart';
import '../../core/network/app_http.dart';
import '../../core/network/cancellation.dart';
import '../../core/util/isolate_json.dart';
import '../../core/security/url_guard.dart';
import '../contract/cloud_provider.dart';
import '../contract/folder_pagination.dart';

/// Публичные ресурсы Яндекс Диска без OAuth.
///
/// Endpoint'ы (официально документированы, авторизация не требуется):
///   GET https://cloud-api.yandex.net/v1/disk/public/resources?public_key=…
///   GET https://cloud-api.yandex.net/v1/disk/public/resources/download
/// Проверено по документации провайдера и живому endpoint'у (раздел 2 плана).
class YandexDiskProvider implements CloudProvider {
  YandexDiskProvider({AppHttpClient? httpClient}) : _http = httpClient;
  final AppHttpClient? _http;

  AppHttpClient get http => _http ?? _default;

  /// R-23: не больше 4 одновременных API-запросов на клиент провайдера —
  /// обход нескольких папок не должен бомбардировать endpoint'ы.
  static final AppHttpClient _default = AppHttpClient(maxConcurrentGets: 4);

  static const String _apiBase = 'https://cloud-api.yandex.net';

  @override
  ProviderId get id => ProviderId.yandexDisk;

  @override
  String get displayName => 'yandex';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pagination: true,
    serverSort: true,
    previews: true,
    streaming: true,
    passwordLinks: false,
    folderDownload: true,
    experimental: false,
  );

  @override
  bool canHandle(LinkTarget target) => target.provider == ProviderId.yandexDisk;

  Map<String, String> _jsonHeaders() => const {'Accept': 'application/json'};

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async {
    final uri = Uri.parse('$_apiBase/v1/disk/public/resources').replace(
      queryParameters: {
        'public_key': target.publicId,
        'preview_size': 'M',
        'preview_crop': 'true',
      },
    );

    final resp = await retryWithBackoff(
      () => http.get(uri, headers: _jsonHeaders()),
    );
    final body = resp.bodyText;
    if (resp.status != 200) {
      throw mapProviderError(
        status: resp.status,
        body: body,
        looksLikePassword: _looksLikePassword,
        detail: 'resolve',
      );
    }

    Map<String, dynamic> json;
    try {
      json = await decodeJsonMap(body);
    } on FormatException {
      throw const ProviderChangedError('resolve-not-json');
    }

    final type = json['type'] as String?;
    final name = (json['name'] as String?) ?? target.publicId;
    if (type == null) {
      throw const ProviderChangedError('resolve-no-type');
    }
    LogService.I.info(
      LogCategory.provider,
      'yandex: resolve ok — $type «$name»',
    );
    return ResolvedLink(
      providerId: id,
      displayName: name,
      target: target,
      isRootFile: type == 'file',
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
    // R-02: отменённый обход не выходит в сеть — экран уже закрыт.
    cancelToken?.throwIfCancelled();
    final params = <String, String>{
      'public_key': link.target.publicId,
      'offset': '$offset',
      'limit': '$limit',
      'preview_size': 'M',
      'preview_crop': 'true',
    };
    // Для корневого файла path отсутствует (раздел 12 плана, п. 0.2: у
    // одиночного публичного файла path='/').
    if (itemIdentity != null &&
        itemIdentity.isNotEmpty &&
        itemIdentity != '/') {
      params['path'] = itemIdentity;
    }
    if (sort != null) {
      params['sort'] = _yandexSort(sort);
    }

    final uri = Uri.parse(
      '$_apiBase/v1/disk/public/resources',
    ).replace(queryParameters: params);
    final resp = await retryWithBackoff(
      () => http.get(uri, headers: _jsonHeaders()),
    );
    final body = resp.bodyText;
    if (resp.status != 200) {
      throw mapProviderError(
        status: resp.status,
        body: body,
        looksLikePassword: _looksLikePassword,
        detail: 'list',
      );
    }

    Map<String, dynamic> json;
    try {
      json = await decodeJsonMap(body);
    } on FormatException {
      throw const ProviderChangedError('list-not-json');
    }
    if (json['type'] == 'file') {
      // Запросили листинг, а это одиночный файл — пустая страница.
      return FolderPage(items: const [], hasMore: false, nextOffset: offset);
    }
    final embedded = json['_embedded'];
    if (embedded is! Map<String, dynamic>) {
      throw const ProviderChangedError('list-no-embedded');
    }
    final items = embedded['items'];
    if (items is! List) {
      throw const ProviderChangedError('list-no-items');
    }
    final total = embedded['total'];
    final parsed = items
        .whereType<Map<String, dynamic>>()
        .map(_parseItem)
        .toList(growable: false);
    // R-08: арифметика пагинации общая для всех движков (contract-слой).
    final page = FolderPaginator.build(
      items: parsed,
      offset: offset,
      limit: limit,
      total: total,
    );
    LogService.I.info(
      LogCategory.provider,
      'yandex: list ${page.items.length} items (offset $offset,'
      ' hasMore=${page.hasMore}, total=${total is int ? total : '—'})',
    );
    return page;
  }

  CloudItem _parseItem(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'file';
    final isFolder = type == 'dir';
    final path = json['path'] as String? ?? '';
    final size = json['size'];
    final modified = json['modified'];
    return CloudItem(
      name: json['name'] as String? ?? '—',
      isFolder: isFolder,
      identity: path,
      size: size is int ? size : (size is num ? size.toInt() : null),
      modified: modified is String ? DateTime.tryParse(modified) : null,
      mimeType: json['mime_type'] as String?,
      previewUrl: json['preview'] as String?,
      canDownload: true,
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async {
    final params = <String, String>{'public_key': link.target.publicId};
    if (identity != null && identity.isNotEmpty && identity != '/') {
      params['path'] = identity;
    }
    final uri = Uri.parse(
      '$_apiBase/v1/disk/public/resources/download',
    ).replace(queryParameters: params);
    final resp = await retryWithBackoff(
      () => http.get(uri, headers: _jsonHeaders()),
    );
    final body = resp.bodyText;
    if (resp.status != 200) {
      throw mapProviderError(
        status: resp.status,
        body: body,
        looksLikePassword: _looksLikePassword,
        detail: 'download',
      );
    }
    Map<String, dynamic> json;
    try {
      json = await decodeJsonMap(body);
    } on FormatException {
      throw const ProviderChangedError('download-not-json');
    }
    final href = json['href'] as String?;
    if (href == null || href.isEmpty) {
      throw const ProviderChangedError('download-no-href');
    }
    LogService.I.info(LogCategory.provider, 'yandex: download-url ok');
    return href;
  }

  static bool _looksLikePassword(String body) =>
      body.contains('password') || body.contains('Password');

  static String _yandexSort(FolderSort sort) {
    // Фидбек 2026-12-10 (п.2): контроллер передаёт серверную сортировку
    // только для полей, которые умеет API (FolderController._serverSorted);
    // type/natural сюда дойти не могут — StateError как защита от рассинхрона.
    final field = switch (sort.field) {
      FolderSortField.name => 'name',
      FolderSortField.date => 'modified',
      FolderSortField.size => 'size',
      FolderSortField.type || FolderSortField.natural => throw StateError(
        'серверная сортировка Яндекса не поддерживает ${sort.field.name}',
      ),
    };
    return sort.direction == FolderSortDirection.ascending ? field : '-$field';
  }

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
