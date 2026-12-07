import 'dart:convert';

import '../../core/errors/app_error.dart';
import '../../core/network/app_http.dart';
import '../../core/security/url_guard.dart';
import '../contract/cloud_provider.dart';

/// Публичные ссылки Облака Mail.ru через неофициальное web API.
///
/// Endpoint'ы подтверждены работой сторонних клиентов и живым тестом
/// (раздел 2 плана, источники [2, 3]):
///   GET https://cloud.mail.ru/api/v2/dispatcher?api=2   — базовый URL выдачи
///   GET https://cloud.mail.ru/api/v2/folder?weblink=…   — метаданные и листинг
///
/// ОГРАНИЧЕНИЯ (честно): API неофициальное и может измениться — все такие
/// случаи переводятся в ProviderChangedError. Ссылки с паролем не
/// поддерживаются (fail-closed): предлагается открыть ссылку у провайдера.
/// IPv6-соединения иногда сбрасываются провайдером — полагаемся на retry.
class MailCloudProvider implements CloudProvider {
  MailCloudProvider({AppHttpClient? httpClient}) : _http = httpClient;
  final AppHttpClient? _http;

  AppHttpClient get http => _http ?? _default;
  static final AppHttpClient _default = AppHttpClient();

  static const String _apiBase = 'https://cloud.mail.ru';
  static const String _folderApi = '$_apiBase/api/v2/folder';
  static const String _dispatcherApi = '$_apiBase/api/v2/dispatcher?api=2';
  static const String _browserUa =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  @override
  ProviderId get id => ProviderId.mailCloud;

  @override
  String get displayName => 'mail';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pagination: true,
    serverSort: false,
    previews: false,
    streaming: false,
    passwordLinks: false,
    folderDownload: false,
    experimental: true,
  );

  @override
  bool canHandle(LinkTarget target) => target.provider == ProviderId.mailCloud;

  Map<String, String> _jsonHeaders() => const {
    'Accept': 'application/json',
    'User-Agent': _browserUa,
  };

  String _encodeWeblink(String weblink) =>
      weblink.split('/').map(Uri.encodeComponent).join('/');

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async {
    final body = await _fetchFolderBody(target.publicId, limit: 1);
    final type = body['type'] as String?;
    final name = (body['name'] as String?) ?? target.publicId;
    if (type != 'file' && type != 'folder') {
      throw const ProviderChangedError('resolve-unknown-type');
    }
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
  }) async {
    final weblink = (itemIdentity == null || itemIdentity.isEmpty)
        ? link.target.publicId
        : itemIdentity;
    final body = await _fetchFolderBody(weblink, offset: offset, limit: limit);
    final type = body['type'] as String?;
    if (type == 'file') {
      return FolderPage(items: const [], hasMore: false, nextOffset: offset);
    }
    final list = body['list'];
    if (list is! List) {
      throw const ProviderChangedError('list-no-list');
    }
    final parsed = list
        .whereType<Map<String, dynamic>>()
        .map(_parseItem)
        .toList(growable: false);
    // total в ответе не гарантирован: hasMore по полноте страницы.
    final nextOffset = offset + parsed.length;
    return FolderPage(
      items: parsed,
      hasMore: parsed.length == limit,
      nextOffset: nextOffset,
    );
  }

  Future<Map<String, dynamic>> _fetchFolderBody(
    String weblink, {
    int offset = 0,
    int limit = 50,
  }) async {
    final uri = Uri.parse(_folderApi).replace(
      queryParameters: {
        'weblink': weblink,
        'offset': '$offset',
        'limit': '$limit',
      },
    );
    final resp = await retryWithBackoff(
      () => http.get(uri, headers: _jsonHeaders()),
    );
    final text = resp.bodyText;
    // Ошибки weblink могут приходить как с HTTP 200, так и с HTTP 400.
    // Разбираем только явные коды, не сохраняя тело с секретной ссылкой.
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      // Для не-JSON ответа ниже используется HTTP-статус.
    }
    final error = _weblinkError(decoded);
    if (error != null) throw error;
    if (resp.status != 200) {
      // 400 без JSON-конверта — бот-защита или изменение API: ссылка уже
      // распознана на предыдущем шаге (detect), и «не удалось распознать»
      // было бы ложью. Только явные признаки в JSON-конверте (ниже)
      // означают проблему самой ссылки.
      if (resp.status == 400) {
        throw const ProviderChangedError('folder-http-400');
      }
      throw mapProviderError(
        status: resp.status,
        body: text,
        looksLikePassword: _looksLikePassword,
        detail: 'folder',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ProviderChangedError('folder-not-json-object');
    }
    final payload = decoded;
    if (payload['status'] != null && payload['status'] != 200) {
      throw ProviderChangedError('folder-status-unexpected');
    }
    final body = payload['body'];
    if (body is! Map<String, dynamic>) {
      throw const ProviderChangedError('folder-no-body');
    }
    return body;
  }

  AppError? _weblinkError(Object? payload) {
    if (payload is! Map<String, dynamic>) return null;
    final body = payload['body'];
    if (body is! Map<String, dynamic>) return null;
    final weblink = body['weblink'];
    if (weblink is! Map<String, dynamic>) return null;
    switch (weblink['error']) {
      case 'not_exists':
      case 'expired':
        return const NotFoundError('weblink-not-found');
      case 'password_required':
        return const PasswordRequiredError('weblink-password-required');
      case 'access_denied':
      case 'forbidden':
        return const AccessDeniedError('weblink-access-denied');
      default:
        return null;
    }
  }

  CloudItem _parseItem(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'file';
    final mtime = json['mtime'];
    return CloudItem(
      name: json['name'] as String? ?? '—',
      isFolder: type == 'folder',
      identity: json['weblink'] as String? ?? '',
      size: json['size'] is int ? json['size'] as int : null,
      modified: mtime is int
          ? DateTime.fromMillisecondsSinceEpoch(mtime * 1000, isUtc: true)
          : null,
      mimeType: json['mime_type'] is String
          ? json['mime_type'] as String
          : null,
      // Only use an explicit provider URL; PreviewCache enforces its host policy.
      previewUrl: json['preview'] is String ? json['preview'] as String : null,
      canDownload: type != 'folder',
    );
  }

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async {
    // Для корневого файла identity отсутствует.
    final weblink = (identity == null || identity.isEmpty)
        ? link.target.publicId
        : identity;

    // Попытка 1: текущий shard из dispatcher. Попытка 2: свежий dispatcher
    // (серверы ротируются; недоступность одного shard'а — норма, см. раздел 7).
    // 404 у конкретного shard'а означает «файла здесь нет», а не «ссылка
    // умерла» — пробуем свежий dispatcher. 403/пароль — настоящие отказы.
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final base = await _weblinkGetBase();
      final url = 'https://${base.host}${base.path}/${_encodeWeblink(weblink)}';
      try {
        await _probe(url);
        return url;
      } on AppError catch (e) {
        lastError = e;
        if (e is AccessDeniedError || e is PasswordRequiredError) {
          rethrow;
        }
      }
    }
    throw ProviderChangedError(
      'download-url-unavailable:${lastError?.runtimeType}',
    );
  }

  Future<Uri> _weblinkGetBase() async {
    final uri = Uri.parse(_dispatcherApi);
    final resp = await retryWithBackoff(
      () => http.get(uri, headers: _jsonHeaders()),
    );
    if (resp.status != 200) {
      // Диспетчер не судит о ссылке: 400 — бот-защита/смена API.
      if (resp.status == 400) {
        throw const ProviderChangedError('dispatcher-http-400');
      }
      throw mapProviderError(
        status: resp.status,
        body: resp.bodyText,
        looksLikePassword: _looksLikePassword,
        detail: 'dispatcher',
      );
    }
    Object? json;
    try {
      json = jsonDecode(resp.bodyText);
    } on FormatException {
      throw const ProviderChangedError('dispatcher-not-json');
    }
    if (json is! Map<String, dynamic>) {
      throw const ProviderChangedError('dispatcher-not-json-object');
    }
    final body = json['body'];
    final servers = body is Map<String, dynamic> ? body['weblink_get'] : null;
    if (servers is! List || servers.isEmpty) {
      throw const ProviderChangedError('dispatcher-no-weblink-get');
    }
    final first = servers.first;
    final rawUrl = first is Map<String, dynamic>
        ? first['url'] as String?
        : null;
    if (rawUrl == null || rawUrl.isEmpty) {
      throw const ProviderChangedError('dispatcher-empty-url');
    }
    final parsed = Uri.tryParse(rawUrl);
    if (parsed == null ||
        parsed.scheme != 'https' ||
        parsed.host.endsWith('.cloud.mail.ru') == false) {
      throw const ProviderChangedError('dispatcher-unexpected-url');
    }
    return parsed;
  }

  /// Пробный GET `Range: bytes=0-0` (раздел 7 плана, п. 1): HEAD не
  /// поддерживается CDN — 405 подтверждён живым тестом.
  Future<void> _probe(String url) async {
    final uri = Uri.parse(url);
    final resp = await http.getStream(
      uri,
      headers: {..._jsonHeaders(), 'Range': 'bytes=0-0'},
      timeout: const Duration(seconds: 20),
    );
    // A server may ignore Range and return the whole file. The headers are
    // enough for this probe; cancel rather than downloading the body twice.
    await resp.stream.listen((_) {}).cancel();
    final status = resp.statusCode;
    if (status == 200 || status == 206) return;
    throw mapProviderError(
      status: status,
      body: null,
      looksLikePassword: _looksLikePassword,
      detail: 'probe',
    );
  }

  static bool _looksLikePassword(String body) =>
      body.contains('password_required') || body.contains('password');

  @override
  Map<String, String> downloadHeaders() => {'User-Agent': _browserUa};
}
