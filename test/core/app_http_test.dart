import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/app_http.dart';

void main() {
  group('AppHttpClient: редиректы', () {
    test('допустимый редирект проходит', () async {
      final client = AppHttpClient(
        client: MockRedirectClient(
          redirects: {
            'https://cloclo51.cloud.mail.ru/public/abc/g/no':
                'https://cloclo52.cloud.mail.ru/public/abc/g/no',
          },
          finalBodies: {
            'https://cloclo52.cloud.mail.ru/public/abc/g/no': 'hello',
          },
        ),
        hostValidator: (_) => true,
      );
      final resp = await client.get(
        Uri.parse('https://cloclo51.cloud.mail.ru/public/abc/g/no'),
      );
      expect(resp.status, 200);
      expect(resp.bodyText, 'hello');
      client.close();
    });

    test('BUG-001: bodyText декодирует UTF-8 (кириллица)', () async {
      // Тела провайдеров и GitHub — UTF-8: String.fromCharCodes собирал из
      // байтов кириллицы mojibake (evidence-тест QA-сессии 2026-12-10).
      final client = AppHttpClient(
        client: MockRedirectClient(
          redirects: const {},
          finalBodies: {
            'https://cloclo51.cloud.mail.ru/public/abc/g/x':
                '{"name": "Летний архив", "note": "ёЁ"}',
          },
        ),
        hostValidator: (_) => true,
      );
      final resp = await client.get(
        Uri.parse('https://cloclo51.cloud.mail.ru/public/abc/g/x'),
      );
      expect(resp.status, 200);
      expect(resp.bodyText, '{"name": "Летний архив", "note": "ёЁ"}');
      client.close();
    });

    test('редирект на недоверенный хост запрещён', () async {
      final client = AppHttpClient(
        client: MockRedirectClient(
          redirects: {
            'https://cloclo51.cloud.mail.ru/public/abc/g/no':
                'https://evil.example.com/steal',
          },
          finalBodies: const {},
        ),
        hostValidator: (uri) =>
            uri.host.endsWith('.cloud.mail.ru') || uri.host == 'cloud.mail.ru',
      );
      await expectLater(
        () => client.get(
          Uri.parse('https://cloclo51.cloud.mail.ru/public/abc/g/no'),
        ),
        throwsA(isA<NetworkError>()),
      );
      client.close();
    });

    test('http-редирект запрещён', () async {
      final client = AppHttpClient(
        client: MockRedirectClient(
          redirects: {
            'https://cloclo51.cloud.mail.ru/x':
                'http://cloclo51.cloud.mail.ru/y',
          },
          finalBodies: const {},
        ),
        hostValidator: (_) => true,
      );
      await expectLater(
        () => client.get(Uri.parse('https://cloclo51.cloud.mail.ru/x')),
        throwsA(isA<NetworkError>()),
      );
      client.close();
    });

    test('слишком много редиректов', () async {
      final client = AppHttpClient(
        client: MockRedirectClient(
          redirects: {
            'https://a.cloud.mail.ru/1': 'https://b.cloud.mail.ru/1',
            'https://b.cloud.mail.ru/1': 'https://c.cloud.mail.ru/1',
            'https://c.cloud.mail.ru/1': 'https://d.cloud.mail.ru/1',
          },
          finalBodies: const {},
        ),
        maxRedirects: 2,
        hostValidator: (_) => true,
      );
      await expectLater(
        () => client.get(Uri.parse('https://a.cloud.mail.ru/1')),
        throwsA(isA<NetworkError>()),
      );
      client.close();
    });

    test('стартовый недоверенный хост отклоняется сразу', () async {
      final client = AppHttpClient(
        client: MockRedirectClient(
          redirects: const {},
          finalBodies: const {'https://ok.example.com/x': 'nope'},
        ),
        hostValidator: (_) => false,
      );
      await expectLater(
        () => client.get(Uri.parse('https://ok.example.com/x')),
        throwsA(isA<InvalidLinkError>()),
      );
      client.close();
    });
  });

  group('retryWithBackoff', () {
    test('транзитная ошибка повторяется и затем успешно завершается', () async {
      var attempts = 0;
      final result = await retryWithBackoff<int>(
        () {
          attempts++;
          if (attempts < 3) {
            throw const NetworkError('flaky');
          }
          return Future.value(42);
        },
        maxAttempts: 5,
        baseDelay: const Duration(milliseconds: 1),
      );
      expect(result, 42);
      expect(attempts, 3);
    });

    test('нетранзитная ошибка не повторяется', () async {
      var attempts = 0;
      await expectLater(
        retryWithBackoff<int>(
          () {
            attempts++;
            throw const NotFoundError('gone');
          },
          maxAttempts: 3,
          baseDelay: const Duration(milliseconds: 1),
        ),
        throwsA(isA<NotFoundError>()),
      );
      expect(attempts, 1);
    });

    test('исчерпание попыток пробрасывает последнюю ошибку', () async {
      var attempts = 0;
      await expectLater(
        retryWithBackoff<int>(
          () {
            attempts++;
            throw const NetworkError('down');
          },
          maxAttempts: 2,
          baseDelay: const Duration(milliseconds: 1),
        ),
        throwsA(isA<NetworkError>()),
      );
      expect(attempts, 2);
    });
  });

  group('GuardedResponse.header', () {
    test('регистронезависимый доступ', () {
      final resp = GuardedResponse(
        status: 206,
        headers: {'Content-Range': 'bytes 0-9/100'},
        bodyBytes: Uint8List(0),
      );
      expect(resp.header('content-range'), 'bytes 0-9/100');
      expect(resp.header('CONTENT-RANGE'), 'bytes 0-9/100');
      expect(resp.header('x-missing'), isNull);
    });
  });

  group('errorFromHttpStatus', () {
    test('маппинг статусов', () {
      expect(errorFromHttpStatus(404), isA<NotFoundError>());
      expect(errorFromHttpStatus(410), isA<NotFoundError>());
      expect(errorFromHttpStatus(403), isA<AccessDeniedError>());
      expect(errorFromHttpStatus(429), isA<RateLimitedError>());
      expect(errorFromHttpStatus(500), isA<NetworkError>());
      expect(errorFromHttpStatus(400), isA<InvalidLinkError>());
    });
  });
  // v0.1.9: версия в User-Agent не должна отставать от релиза —
  // литерал в app_http.dart сверяется с pubspec.yaml.
  group('AppHttpClient: User-Agent синхронизирован с версией', () {
    test('UA содержит версию из pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(
        r'^version:\s*(\d+\.\d+\.\d+)',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(match, isNotNull, reason: 'pubspec.yaml должен содержать version');
      final client = AppHttpClient();
      addTearDown(client.close);
      expect(client.userAgent, contains('Dazed/${match!.group(1)}'));
    });
  });

  group('AppHttpClient: фоллбек без фабрики подключений', () {
    test(
      'транспортный сбой -> одна попытка простым клиентом -> успех',
      () async {
        final client = AppHttpClient(
          client: FailThenOkClient(
            failures: 1,
            bodies: {
              'https://cloud-api.yandex.net/v1/disk/public/resources': 'ok',
            },
          ),
          plainClient: FailThenOkClient(
            failures: 0,
            bodies: {
              'https://cloud-api.yandex.net/v1/disk/public/resources': 'ok',
            },
          ),
          hostValidator: (_) => true,
        );
        final resp = await client.get(
          Uri.parse('https://cloud-api.yandex.net/v1/disk/public/resources'),
        );
        expect(resp.status, 200);
        expect(resp.bodyText, 'ok');
        client.close();
      },
    );

    test(
      'после успешного фоллбека дальнейшие запросы идут простым клиентом',
      () async {
        final plain = FailThenOkClient(failures: 0, bodies: {});
        final client = AppHttpClient(
          client: FailThenOkClient(
            failures: 1,
            bodies: {
              'https://cloud-api.yandex.net/a': 'first',
              'https://cloud-api.yandex.net/b': 'second',
            },
          ),
          plainClient: plain,
          hostValidator: (_) => true,
        );
        await client.get(Uri.parse('https://cloud-api.yandex.net/a'));
        await client.get(Uri.parse('https://cloud-api.yandex.net/b'));
        // Фабричный клиент больше не используется после успешного фоллбека.
        expect(plain.calls, 2);
        client.close();
      },
    );

    test('обе попытки падают -> наружу уходит сетевая ошибка', () async {
      final client = AppHttpClient(
        client: FailThenOkClient(failures: 99, bodies: const {}),
        plainClient: FailThenOkClient(failures: 99, bodies: const {}),
        hostValidator: (_) => true,
      );
      await expectLater(
        client.get(Uri.parse('https://cloud-api.yandex.net/x')),
        throwsA(isA<NetworkError>().having((e) => e.code, 'code', 'network')),
      );
      client.close();
    });
  });
}

/// Простой mock-клиент с картой редиректов и финальных ответов.
class MockRedirectClient extends http.BaseClient {
  MockRedirectClient({required this.redirects, required this.finalBodies});

  final Map<String, String> redirects;
  final Map<String, String> finalBodies;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url.toString();
    final location = redirects[url];
    if (location != null) {
      return http.StreamedResponse(
        Stream.value(utf8.encode('')),
        301,
        headers: {'location': location},
      );
    }
    final body = finalBodies[url];
    if (body == null) {
      return http.StreamedResponse(Stream.value(utf8.encode('')), 404);
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  @override
  void close() {}
}

class FailThenOkClient extends http.BaseClient {
  FailThenOkClient({required this.failures, required this.bodies});

  /// Сколько раз ответить транспортной ошибкой.
  final int failures;
  final Map<String, String> bodies;
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    if (calls <= failures) {
      throw const NetworkError('transport: SocketException');
    }
    final body = bodies[request.url.toString()] ?? '';
    return http.StreamedResponse(
      Stream.value(body.codeUnits),
      200,
      headers: {'content-type': 'text/plain'},
    );
  }
}
