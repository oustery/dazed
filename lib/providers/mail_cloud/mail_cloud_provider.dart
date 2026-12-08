import 'dart:async';
import 'dart:convert';

import '../../core/errors/app_error.dart';
import '../../core/network/app_http.dart';
import '../../core/network/cancellation.dart';
import '../../core/util/isolate_json.dart';
import '../../core/security/url_guard.dart';
import '../contract/cloud_provider.dart';
import '../contract/folder_pagination.dart';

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

  /// R-23: не больше 4 одновременных API-запросов на клиент провайдера
  /// (API неофициальное — щадящий режим особенно важен).
  static final AppHttpClient _default = AppHttpClient(maxConcurrentGets: 4);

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
    // v0.1.9: разбор без исключений приведения типа — любой неожиданный
    // тип поля означает «формат изменился» (ProviderChangedError), а не
    // сетевой сбой: раньше TypeError отсюда превращался в «Проблема
    // с сетью» при рабочей сети (catch (e) в LibraryController.add).
    final rawType = body['type'];
    final type = rawType is String ? rawType : null;
    final rawName = body['name'];
    final name = rawName is String && rawName.isNotEmpty
        ? rawName
        : target.publicId;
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
    CancellationToken? cancelToken,
  }) async {
    // R-02: отменённый обход не выходит в сеть — экран уже закрыт.
    cancelToken?.throwIfCancelled();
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
    // R-08: total не гарантирован — hasMore по полноте страницы.
    return FolderPaginator.build(items: parsed, offset: offset, limit: limit);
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
    Map<String, dynamic> payload;
    try {
      // v0.1.10: большие листинги — в изоляте (см. decodeJsonMap).
      payload = await decodeJsonMap(text);
    } on FormatException {
      throw const ProviderChangedError('folder-not-json');
    }
    final statusField = payload['status'];
    if (statusField is int && statusField != 200) {
      // Ошибки приходят и с HTTP 200 внутри status/body. Нечисловой
      // status (например строка) — не ошибка конверта: разбор продолжит
      // проверка body и типовых полей.
      final bodyObj = payload['body'];
      final err = bodyObj is Map<String, dynamic>
          ? (bodyObj['weblink'] is Map<String, dynamic>
                ? (bodyObj['weblink']['error'] is String
                      ? bodyObj['weblink']['error'] as String
                      : null)
                : null)
          : null;
      switch (err) {
        case 'not_exists':
        case 'expired':
          throw NotFoundError(err);
        case 'password_required':
          throw PasswordRequiredError(err);
        case 'access_denied':
        case 'forbidden':
          throw AccessDeniedError(err);
        default:
          throw ProviderChangedError('folder-status-$statusField');
      }
    }
    final body = payload['body'];
    if (body is! Map<String, dynamic>) {
      throw const ProviderChangedError('folder-no-body');
    }
    return body;
  }

  CloudItem _parseItem(Map<String, dynamic> json) {
    // Безопасные приведения: неожиданный тип поля — данные-заглушки,
    // а не краш с TypeError (который раньше маскировался под сеть).
    final rawType = json['type'];
    final type = rawType is String ? rawType : null;
    final mtime = json['mtime'];
    final rawName = json['name'];
    final rawWeblink = json['weblink'];
    return CloudItem(
      name: rawName is String && rawName.isNotEmpty ? rawName : '—',
      isFolder: type == 'folder',
      identity: rawWeblink is String ? rawWeblink : '',
      size: json['size'] is int ? json['size'] as int : null,
      modified: mtime is int
          ? DateTime.fromMillisecondsSinceEpoch(mtime * 1000, isUtc: true)
          : null,
      mimeType: null,
      previewUrl: null,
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
    Map<String, dynamic> json;
    try {
      json = jsonDecode(resp.bodyText) as Map<String, dynamic>;
    } on FormatException {
      throw const ProviderChangedError('dispatcher-not-json');
    }
    final body = json['body'];
    final servers = body is Map<String, dynamic> ? body['weblink_get'] : null;
    if (servers is! List || servers.isEmpty) {
      throw const ProviderChangedError('dispatcher-no-weblink-get');
    }
    final first = servers.first;
    final rawUrlField = first is Map<String, dynamic> ? first['url'] : null;
    final rawUrl = rawUrlField is String ? rawUrlField : null;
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
    unawaited(resp.stream.drain<void>().catchError((_) {}));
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
