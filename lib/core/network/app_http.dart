import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../errors/app_error.dart';
import '../security/url_guard.dart';
import 'connect_factory.dart';

/// Классификация ошибки HTTP для retry-политики.
class HttpStatusException implements Exception {
  HttpStatusException(this.status, {this.retryAfter});
  final int status;
  final Duration? retryAfter;

  bool get isTransient => status >= 500 || status == 429;
}

/// HTTP-клиент с ручной проверкой каждого редиректа (раздел 8 плана):
/// переходы разрешены только на HTTPS-хосты из белого списка, TLS не
/// отключается никогда.
class AppHttpClient {
  AppHttpClient({
    http.Client? client,
    UrlGuard? guard,
    this.userAgent = 'Dazed/0.1.0 (public cloud links library)',
    this.maxRedirects = 5,
    bool Function(Uri uri)? hostValidator,
  }) : client = client ?? _defaultClient(),
       guard = guard ?? const UrlGuard(),
       _hostValidator = hostValidator;

  final http.Client client;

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
  Future<GuardedResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final response = await _sendGuarded(
      http.Request('GET', uri)..followRedirects = false,
      headers: _baseHeaders(headers),
      timeout: timeout,
    );
    final body = await response.stream.toBytes().timeout(timeout);
    return GuardedResponse(
      status: response.statusCode,
      headers: response.headers,
      bodyBytes: body,
    );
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

  Future<http.StreamedResponse> _sendGuarded(
    http.Request request, {
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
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
        throw NetworkError('transport: ${e.runtimeType}');
      }

      final status = response.statusCode;
      if (status >= 300 && status < 400) {
        // Тело редиректа не нужно
        unawaited(response.stream.drain<void>().catchError((_) {}));
        final location = response.headers['location'];
        if (location == null) {
          throw NetworkError('redirect-without-location:$status');
        }
        Uri next;
        try {
          next = request.url.resolveUri(Uri.parse(location)).normalizePath();
        } on FormatException {
          throw NetworkError('bad-redirect-location');
        }
        // HTTPS обязателен на каждом хопе независимо от валидатора хостов
        if (next.scheme.toLowerCase() != 'https' || !hostAllowed(next)) {
          throw NetworkError('redirect-to-disallowed-host');
        }
        current = http.Request('GET', next)
          ..followRedirects = false
          ..headers.addAll(headers);
        continue;
      }
      return response;
    }
    throw NetworkError('too-many-redirects');
  }

  void close() => client.close();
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

  String get bodyText => String.fromCharCodes(bodyBytes);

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
