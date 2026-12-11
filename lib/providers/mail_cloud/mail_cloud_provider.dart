import 'dart:async';
import 'dart:convert';

import '../../core/errors/app_error.dart';
import '../../core/log/log_service.dart';
import '../../core/media/media_type.dart';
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
    // Аудит видео: превью видео/фото включены — view-хост API folder.
    previews: true,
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
    // v0.1.11: анти-бот край Mail.ru отклоняет запросы без браузерного
    // контекста (полевой отчёт v0.1.10: HTTP 400 folder API в мобильной
    // сети при работающем API с других сетей). Referer/Accept-Language —
    // безобидные заголовки, сближающие запрос с браузерным профилем.
    'Accept-Language': 'ru,en;q=0.8',
    'Referer': 'https://cloud.mail.ru/',
  };

  /// Ошибка weblink из JSON-конверта Mail.ru ('invalid', 'not_exists', …)
  /// или null, если конверта нет (HTML анти-бота, пустое тело).
  ///
  /// Проверено в поле и из песочницы: Mail.ru возвращает свои ошибки и
  /// с HTTP 400 (не только с HTTP 200 + status), поэтому 400 нельзя
  /// классифицировать без чтения тела.
  static String? _weblinkEnvelopeError(String text) {
    try {
      final v = jsonDecode(text);
      if (v is! Map<String, dynamic>) return null;
      final body = v['body'];
      if (body is! Map<String, dynamic>) return null;
      final w = body['weblink'];
      if (w is! Map<String, dynamic>) return null;
      final e = w['error'];
      return e is String ? e : null;
    } on FormatException {
      return null;
    }
  }

  String _encodeWeblink(String weblink) =>
      weblink.split('/').map(Uri.encodeComponent).join('/');

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async {
    LogService.I.info(LogCategory.provider, 'mail: resolve ${target.publicId}');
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
    LogService.I.info(LogCategory.provider, 'mail: resolve ok — $type «$name»');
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
    // Аудит видео: конверт folder API отдаёт count как ОБЪЕКТ
    // {"folders": n, "files": m} (живой тест). Итог — сумма папок и
    // файлов; с ней счётчик экрана показывает «n из m», а hasMore
    // считается сравнением, а не полнотой страницы (R-08).
    final rawCount = body['count'];
    final countObj = rawCount is Map<String, dynamic> ? rawCount : null;
    final folders = countObj?['folders'];
    final files = countObj?['files'];
    final total = (folders is int && files is int) ? folders + files : null;
    final page = FolderPaginator.build(
      items: parsed,
      offset: offset,
      limit: limit,
      total: total,
    );
    LogService.I.info(
      LogCategory.provider,
      'mail: list ${page.items.length} items'
      ' (offset $offset, hasMore=${page.hasMore}, total ${page.total}, '
      'weblink $weblink)',
    );
    return page;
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
    // v0.1.14: 400 без конверта (анти-бот край) — временное сетезависимое
    // состояние (полевые отчёты v0.1.10 и v0.1.13: тот же запрос из другой
    // сети проходит). Вместо немедленного отказа — одна повторная попытка
    // «как браузер»: GET публичной страницы тем же клиентом (пул держит
    // то же соединение), куки страницы и Referer страницы уходят с
    // API-запросом. Конвертные ошибки (invalid/not_exists) — окончательные,
    // повторов не запускают.
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      var headers = _jsonHeaders();
      if (attempt > 0) {
        final cookie = await _publicPageCookie(weblink);
        if (cookie != null) {
          headers = {
            ...headers,
            'Cookie': cookie,
            'Referer': '$_apiBase/public/${_encodeWeblink(weblink)}',
          };
        }
      }
      final resp = await retryWithBackoff(
        () => http.get(uri, headers: headers),
      );
      final text = resp.bodyText;
      if (resp.status != 200) {
        // v0.1.11: разбор 400 по конверту. Mail.ru отвечает и «своими»
        // ошибками с HTTP 400 + JSON-конвертом (invalid — формат weblink не
        // принят), и анти-ботом без конверта — сетезависимо. Прежний код
        // объявлял ЛЮБОЙ 400 «провайдер изменил ответы» — это путало
        // полевой разбор.
        if (resp.status == 400) {
          final envelopeError = _weblinkEnvelopeError(text);
          if (envelopeError == 'invalid') {
            throw const InvalidLinkError('mail-weblink-invalid');
          }
          if (envelopeError == 'not_exists') {
            throw const NotFoundError('folder');
          }
          // Конверта нет: край Mail.ru отклоняет запросы этого клиента.
          // Тело ошибки (обезличенно) — в журнал: без него причина
          // анти-бота в полевом логе была невидима (v0.1.13).
          LogService.I.warn(
            LogCategory.http,
            'mail: folder API 400 без конверта'
            ' (попытка ${attempt + 1}/2): ${describeResponseBody(text)}',
          );
          lastError = const NetworkError('mail-edge-400');
          continue;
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
    throw lastError ?? const NetworkError('mail-edge-400');
  }

  /// Куки публичной страницы (best-effort) для повторной попытки «как
  /// браузер»: браузер перед API загружает страницу, куки уходят с
  /// API-запросом. null — страница недоступна или куки не отдались.
  /// Несколько Set-Cookie http-клиент склеивает запятыми: берём первый
  /// cookie-pair (до «;»).
  Future<String?> _publicPageCookie(String weblink) async {
    final GuardedResponse resp;
    try {
      resp = await http.get(
        Uri.parse('$_apiBase/public/${_encodeWeblink(weblink)}'),
        headers: _jsonHeaders(),
        timeout: const Duration(seconds: 20),
      );
    } on AppError {
      return null;
    }
    if (resp.status != 200) return null;
    final raw = resp.header('set-cookie');
    if (raw == null || raw.isEmpty) return null;
    final first = raw.split(';').first.trim();
    return first.isEmpty ? null : first;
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
      // Аудит видео: превью видео/фото — thumb-хост Облака. Формат
      // подтверждён живым тестом (HTML публичной страницы строит
      // такие же URL; сегмент после /thumb/ не валидируется).
      previewUrl: _previewUrl(
        rawWeblink,
        type,
        fileName: rawName is String ? rawName : null,
      ),
      canDownload: type != 'folder',
    );
  }

  /// Превью-URL медиафайла по weblink. Аудит видео: сетка папки Mail.ru
  /// показывала только иконки-заглушки. Формат:
  /// `https://thumb.cloud.mail.ru/weblink/thumb/vxw0/<weblink>?wm=true`
  /// — как в meta og:image публичной страницы (живой тест: JPEG 200 OK).
  /// Только фото/видео: для документов thumb отвечает ошибкой.
  static String? _previewUrl(
    Object? rawWeblink,
    String? type, {
    String? fileName,
  }) {
    if (rawWeblink is! String || rawWeblink.isEmpty) return null;
    if (type == 'folder') return null;
    final name = fileName ?? '';
    final kind = const MediaTypeDetector().detect(
      mimeType: null,
      fileName: name,
    );
    if (kind != MediaKind.image && kind != MediaKind.video) return null;
    return '$_thumbBase${_encodeWeblinkStatic(rawWeblink)}?wm=true';
  }

  /// Кодирование сегментов weblink для статического контекста.
  static String _encodeWeblinkStatic(String weblink) =>
      weblink.split('/').map(Uri.encodeComponent).join('/');

  static const String _thumbBase =
      'https://thumb.cloud.mail.ru/weblink/thumb/vxw0/';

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
    // v0.1.12: попытка 3 — шард из HTML публичной страницы (алгоритм
    // плагина CloudMailRu: в разметке страницы есть блок DISPATCHERS с
    // «weblink_get»: {«url»: …}). Край API и страницы обслуживаются
    // разными узлами: на сетях с анти-ботом dispatcher может
    // отклоняться при живой странице. Ошибка получения базы (в т. ч.
    // dispatcher-http-400) не завершает поиск — включает следующую
    // попытку, как и неудачный probe.
    for (var attempt = 0; attempt < 3; attempt++) {
      final source = attempt < 2 ? 'dispatcher' : 'page-shard';
      LogService.I.info(
        LogCategory.provider,
        'mail: download-url попытка ${attempt + 1}/3 ($source),'
        ' weblink $weblink',
      );
      final Uri? base;
      try {
        base = attempt < 2
            ? await _weblinkGetBase()
            : await _pageWeblinkGetBase(weblink);
      } on AppError catch (e) {
        lastError = e;
        continue;
      }
      if (base == null) {
        lastError = const ProviderChangedError('page-shard-missing');
        continue;
      }
      final url = 'https://${base.host}${base.path}/${_encodeWeblink(weblink)}';
      try {
        await _probe(url);
        LogService.I.info(
          LogCategory.provider,
          'mail: download-url ok ($source)',
        );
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

  /// Базовый URL shard'а weblink_get из HTML публичной страницы —
  /// запасной источник (не контракт): null при недоступной странице или
  /// разметке без shard'а.
  static final RegExp _pageShardRe = RegExp(
    r'"weblink_get"\s*:\s*\{[^}]*?"url"\s*:\s*"([^"]+)"',
  );

  Future<Uri?> _pageWeblinkGetBase(String weblink) async {
    final GuardedResponse resp;
    try {
      resp = await http.get(
        Uri.parse('$_apiBase/public/${_encodeWeblink(weblink)}'),
        headers: _jsonHeaders(),
        timeout: const Duration(seconds: 20),
      );
    } on AppError {
      return null;
    }
    if (resp.status != 200) return null;
    final match = _pageShardRe.firstMatch(resp.bodyText);
    if (match == null) return null;
    return Uri.tryParse(match.group(1)!);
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

  @override
  Stream<List<int>> transformDownload(
    ResolvedLink link,
    Stream<List<int>> raw, {
    int byteOffset = 0,
    String? identity,
  }) => raw;
}
