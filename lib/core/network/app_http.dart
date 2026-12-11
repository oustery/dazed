import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../errors/app_error.dart';
import '../log/log_service.dart';
import '../security/url_guard.dart';
import 'connect_factory.dart';
import 'redirect_policy.dart';
import 'transport_fallback.dart';

/// Классификация ошибки HTTP для retry-политики.
class HttpStatusException implements Exception {
  HttpStatusException(this.status, {this.retryAfter});
  final int status;
  final Duration? retryAfter;

  bool get isTransient => status >= 500 || status == 429;
}

/// Класс и сообщение транспортного исключения без сетевых адресов (R-04).
///
/// Зачем: прежде в NetworkError уходил только `transport: ${e.runtimeType}` —
/// класс без сообщения. Полевая диагностика (история v0.1.1–v0.1.4) показала,
/// что «SocketException» без деталей не отличить от «connection reset» и
/// «certificate verify failed». Теперь сохраняем класс и сообщение, но
/// вырезаем URL, домены и IP-литералы: ссылка трактуется как секрет доступа
/// (раздел 8 плана) и в ошибки не попадает никогда.
String describeTransportError(Object e, {int maxLength = 220}) {
  var s = e.toString();
  // Схема://... — целиком, вместе с путём и query.
  s = s.replaceAll(RegExp(r'[a-zA-Z][a-zA-Z0-9+.\-]*://\S+'), '');
  // IPv4-литералы.
  s = s.replaceAll(RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b'), '');
  // IPv6-литералы (две и более пары с двоеточием).
  s = s.replaceAll(
    RegExp(r'\b(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}\b'),
    '',
  );
  // Домено-подобные токены: disk.yandex.net, cloud.mail.ru и т.п.
  s = s.replaceAll(
    RegExp(r'\b(?:[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}\b'),
    '',
  );
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceAll(' ,', ',').replaceAll(' .', '.');
  if (s.length > maxLength) {
    s = '${s.substring(0, maxLength)}…';
  }
  return 'transport: $s';
}

/// Фрагмент тела ответа для журнала (v0.1.14): URL вырезаются — ссылка
/// трактуется как секрет доступа (R-04, раздел 8 плана); пробелы
/// схлопываются, длина ограничена. Тело ошибки провайдера (анти-бот
/// страница, конверт ошибки) — то, чего не хватало полевому разбору.
String describeResponseBody(Object body, {int maxLength = 300}) {
  var s = body.toString();
  s = s.replaceAll(RegExp(r'[a-zA-Z][a-zA-Z0-9+.\-]*://\S+'), '');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.length > maxLength) {
    s = '${s.substring(0, maxLength)}…';
  }
  return s;
}

/// Простой семафор параллельности (R-23, итерация «Надёжность»).
///
/// Зачем: retryWithBackoff уважает Retry-After, но параллельные обходы
/// нескольких папок независимо бомбардировали API провайдера — общего
/// ограничения «не больше N одновременных запросов у клиента» не было.
/// Ограничиваются только GET-запросы полного тела (API-вызовы); потоковые
/// загрузки не ограничиваются — у очереди загрузок собственная
/// параллельность (2 задачи).
class RequestSemaphore {
  RequestSemaphore(this.max);

  /// Максимальное число одновременных операций.
  final int max;

  final List<Completer<void>> _waiters = [];
  int _active = 0;

  Future<T> run<T>(Future<T> Function() operation) async {
    await _acquire();
    try {
      return await operation();
    } finally {
      _release();
    }
  }

  Future<void> _acquire() {
    if (_active < max) {
      _active++;
      return Future.value();
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    return completer.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      // FIFO: пробуждаем первого ждущего, слот переходит к нему.
      _waiters.removeAt(0).complete();
    } else {
      _active--;
    }
  }
}

/// HTTP-клиент с ручной проверкой каждого редиректа (раздел 8 плана):
/// переходы разрешены только на HTTPS-хосты из белого списка, TLS не
/// отключается никогда.
class AppHttpClient {
  AppHttpClient({
    http.Client? client,
    http.Client? plainClient,
    UrlGuard? guard,
    // v0.1.9: версия в UA — литерал, но тест test/core/app_http_test.dart
    // сверяет её с pubspec (упреждение дрейфа версий между релизами).
    this.userAgent = 'Dazed/0.1.29 (public cloud links library)',
    this.maxRedirects = 5,
    bool Function(Uri uri)? hostValidator,
    int? maxConcurrentGets,
  }) : client = client ?? _defaultClient(),
       guard = guard ?? const UrlGuard(),
       _hostValidator = hostValidator,
       _plainClient = plainClient,
       _getSemaphore = maxConcurrentGets == null
           ? null
           : RequestSemaphore(maxConcurrentGets) {
    // R-09: правила переходов и фоллбек транспорта — отдельные стратегии
    // (redirect_policy.dart, transport_fallback.dart) со своими тестами.
    _redirectPolicy = RedirectPolicy(
      maxRedirects: maxRedirects,
      hostAllowed: hostAllowed,
    );
    _transportFallback = TransportFallback();
  }

  final http.Client client;

  /// Семафор GET-запросов (R-23) — null означает «без ограничения».
  final RequestSemaphore? _getSemaphore;

  /// Политика редиректов (R-09): чистые правила переходов.
  late final RedirectPolicy _redirectPolicy;

  /// Фоллбек транспорта (R-09): выбор клиента и запоминание «фабрика вредит».
  late final TransportFallback _transportFallback;

  /// Клиент без фабрики подключений.
  ///
  /// Зачем: connectIpv4First лечил зависший IPv6, но на устройствах
  /// v0.1.4 (скриншоты диагностики) HTTPS-запросы рвались после
  /// TCP-подключения. Диагностика теперь изолирует причину (повтор без
  /// фабрики), а здесь — самоисцеление: если простой клиент дошёл до
  /// ответа там, где фабричный получил транспортный сбой, все дальнейшие
  /// запросы идут без фабрики (белые списки и проверки редиректов не
  /// меняются — меняется только способ открыть TCP).
  http.Client? _plainClient;

  static http.Client _defaultPlainClient() {
    final inner = HttpClient()..idleTimeout = const Duration(seconds: 30);
    return IOClient(inner);
  }

  http.Client _ensurePlainClient() {
    _plainClient ??= _defaultPlainClient();
    return _plainClient!;
  }

  /// Новая копия запроса: пакет:http не позволяет отправить объект дважды.
  http.Request _cloneRequest(http.Request r) {
    final c = http.Request(r.method, r.url)
      ..followRedirects = r.followRedirects
      ..maxRedirects = r.maxRedirects
      ..headers.addAll(r.headers);
    if (r.bodyBytes.isNotEmpty) c.bodyBytes = r.bodyBytes;
    return c;
  }

  /// Дефолтный клиент: IPv4-first подключение с бюджетом на адрес.
  /// Лечит «молча» отброшенный IPv6 на мобильных сетях (см. connect_factory).
  /// В тестах подставляется MockClient — фабрика не используется.
  static http.Client _defaultClient() {
    final inner = HttpClient()
      ..idleTimeout = const Duration(seconds: 30)
      ..connectionFactory = connectIpv4First;
    return IOClient(inner);
  }

  final UrlGuard guard;
  final String userAgent;
  final int maxRedirects;
  final bool Function(Uri uri)? _hostValidator;

  bool hostAllowed(Uri uri) =>
      _hostValidator?.call(uri) ?? guard.isAllowedDataHost(uri);

  Map<String, String> _baseHeaders([Map<String, String>? extra]) => {
    'User-Agent': userAgent,
    ...?extra,
  };

  /// GET с полным телом в памяти (для API-ответов и небольших файлов).
  /// Ограничен семафором клиента (R-23), если он задан.
  Future<GuardedResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) {
    Future<GuardedResponse> doRequest() async {
      final response = await _sendGuarded(
        http.Request('GET', uri)..followRedirects = false,
        headers: _baseHeaders(headers),
        timeout: timeout,
      );
      final body = await response.stream.toBytes().timeout(timeout);
      // v0.1.13: итог запроса — в журнал (полный лог).
      LogService.I.info(
        LogCategory.http,
        'GET ${uri.host}${uri.path} → ${response.statusCode}'
        ' (${body.length} B)',
      );
      return GuardedResponse(
        status: response.statusCode,
        headers: response.headers,
        bodyBytes: body,
      );
    }

    final semaphore = _getSemaphore;
    if (semaphore == null) return doRequest();
    return semaphore.run(doRequest);
  }

  /// GET с потоковым телом (для загрузок, включая Range-запросы).
  /// Ответ должен быть потреблён до закрытия клиента.
  Future<http.StreamedResponse> getStream(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    return _sendGuarded(
      http.Request('GET', uri)..followRedirects = false,
      headers: _baseHeaders(headers),
      timeout: timeout,
    );
  }

  /// POST с JSON-телом (v0.1.28, фидбек п.6: команды Mega API).
  /// Лимитер общий с GET: команды Mega редки (одна на resolve/download).
  Future<GuardedResponse> postJson(
    Uri uri,
    Object body, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) {
    Future<GuardedResponse> doRequest() async {
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..body = jsonEncode(body);
      final response = await _sendGuarded(
        request,
        headers: _baseHeaders({
          ...?headers,
          'content-type': 'application/json',
        }),
        timeout: timeout,
      );
      final bodyBytes = await response.stream.toBytes().timeout(timeout);
      LogService.I.info(
        LogCategory.http,
        'POST ${uri.host}${uri.path} → ${response.statusCode} '
        '(${bodyBytes.length} B)',
      );
      return GuardedResponse(
        status: response.statusCode,
        headers: response.headers,
        bodyBytes: bodyBytes,
      );
    }

    final semaphore = _getSemaphore;
    if (semaphore == null) return doRequest();
    return semaphore.run(doRequest);
  }

  Future<http.StreamedResponse> _sendGuarded(
    http.Request request, {
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    // v0.1.13: полный лог — старт запроса, ошибка, длительность.
    final log = LogService.I;
    final sw = Stopwatch()..start();
    log.debug(
      LogCategory.http,
      '→ ${request.method} ${request.url.host}${request.url.path}',
    );
    try {
      final response = await _transportFallback.send(
        withPrimary: () => _sendGuardedWith(request, headers, timeout, client),
        withPlain: () => _sendGuardedWith(
          _cloneRequest(request),
          headers,
          timeout,
          _ensurePlainClient(),
        ),
      );
      sw.stop();
      log.debug(
        LogCategory.http,
        '← ${response.statusCode} от ${request.url.host}'
        ' (${sw.elapsedMilliseconds} ms)',
      );
      return response;
    } on AppError catch (e) {
      sw.stop();
      log.error(
        LogCategory.http,
        '✗ ${request.method} ${request.url.host}${request.url.path}:'
        ' ${e.code} (${sw.elapsedMilliseconds} ms)',
        e.detail,
      );
      rethrow;
    } on Object {
      sw.stop();
      rethrow;
    }
  }

  Future<http.StreamedResponse> _sendGuardedWith(
    http.Request request,
    Map<String, String> headers,
    Duration timeout,
    http.Client client,
  ) async {
    if (!hostAllowed(request.url)) {
      throw const InvalidLinkError('host-not-allowed');
    }

    var current = request;
    current.headers.addAll(headers);

    for (var hop = 0; hop <= maxRedirects; hop++) {
      late http.StreamedResponse response;
      try {
        response = await client
            .send(current)
            .timeout(
              timeout,
              onTimeout: () => throw const NetworkError('timeout'),
            );
      } on AppError {
        rethrow;
      } catch (e) {
        throw NetworkError(describeTransportError(e));
      }

      final status = response.statusCode;
      if (status >= 300 && status < 400) {
        // Тело редиректа не нужно
        unawaited(response.stream.drain<void>().catchError((_) {}));
        // R-09: решение о переходе — чистая RedirectPolicy.
        // Location резолвится от URL текущего хопа (прежде — от исходного
        // запроса; для цепочек относительных Location это было ошибкой).
        final decision = _redirectPolicy.next(
          current.url,
          status,
          response.headers['location'],
          hop,
        );
        switch (decision) {
          case RedirectStop(:final error):
            throw error;
          case RedirectFollow(:final target):
            // v0.1.14: каждый hop цепочки — в журнал (полевая диагностика:
            // редиректы github.com/objects.githubusercontent.com и shard'ов
            // mail.ru раньше были невидимы).
            LogService.I.debug(
              LogCategory.http,
              '↪ $status → ${target.host}${target.path}',
            );
            current = http.Request('GET', target)
              ..followRedirects = false
              ..headers.addAll(headers);
        }
        continue;
      }
      return response;
    }
    throw NetworkError('too-many-redirects');
  }

  void close() {
    client.close();
    // BUG-009: plain-клиент ленивый — закрываем, только если создавался,
    // чтобы close() не поднимал его заново.
    _plainClient?.close();
    _plainClient = null;
  }
}

/// Ответ с полным телом.
class GuardedResponse {
  const GuardedResponse({
    required this.status,
    required this.headers,
    required this.bodyBytes,
  });

  final int status;
  final Map<String, String> headers;
  final Uint8List bodyBytes;

  /// Тело как текст. Серверы провайдеров и GitHub отдают UTF-8:
  /// String.fromCharCodes превращал каждый байт в отдельный code unit
  /// и портил кириллицу (BUG-001) — декодируем по UTF-8, битые
  /// последовательности заменяются, а не роняют разбор.
  String get bodyText => utf8.decode(bodyBytes, allowMalformed: true);

  /// Заголовок без учёта регистра.
  String? header(String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
    }
    return null;
  }
}

/// Повторные попытки с экспоненциальной задержкой и джиттером,
/// с учётом Retry-After (раздел 7 плана, п. 5).
Future<T> retryWithBackoff<T>(
  Future<T> Function() operation, {
  int maxAttempts = 3,
  Duration baseDelay = const Duration(milliseconds: 400),
  Duration maxDelay = const Duration(seconds: 8),
  Random? random,
  bool Function(Object error)? isTransient,
  Duration Function(Object error)? delayHint,
}) async {
  final rnd = random ?? Random();
  Object? lastError;
  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      return await operation();
    } catch (e) {
      lastError = e;
      final transient = isTransient?.call(e) ?? _defaultIsTransient(e);
      if (!transient || attempt == maxAttempts) rethrow;
      var delay = baseDelay * pow(2, attempt - 1).toDouble();
      if (delay > maxDelay) delay = maxDelay;
      final hint = delayHint?.call(e);
      if (hint != null && hint > delay) delay = hint;
      final jitterMs = rnd.nextInt((delay.inMilliseconds * 0.3).round() + 1);
      await Future<void>.delayed(delay + Duration(milliseconds: jitterMs));
    }
  }
  throw lastError!;
}

bool _defaultIsTransient(Object error) {
  if (error is NetworkError) return true;
  if (error is HttpStatusException) return error.isTransient;
  if (error is RateLimitedError) return true;
  if (error is TimeoutException) return true;
  return false;
}
