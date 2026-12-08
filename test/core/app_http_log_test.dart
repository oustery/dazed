import 'dart:convert';
import 'dart:io';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/log/log_service.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// v0.1.13: HTTP-слой пишет в журнал старт запроса, итог и ошибки.
void main() {
  setUp(() {
    LogService.resetForTests();
  });

  tearDown(LogService.resetForTests);

  test(
    'успешный GET попадает в журнал: старт, итог со статусом и телом',
    () async {
      final client = AppHttpClient(
        client: MockClient((request) async => http.Response('hello', 200)),
        hostValidator: (_) => true,
      );
      final resp = await client.get(
        Uri.parse('https://api.example.com/v1/data'),
      );
      expect(resp.status, 200);

      final messages = LogService.I.entries.map((e) => e.message).toList();
      expect(
        messages.any((m) => m.contains('→ GET api.example.com/v1/data')),
        isTrue,
        reason: messages.join(' | '),
      );
      expect(
        messages.any((m) => m.startsWith('GET api.example.com/v1/data → 200')),
        isTrue,
      );
      client.close();
    },
  );

  test('сетевой сбой — запись уровня error с кодом ошибки', () async {
    final client = AppHttpClient(
      client: MockClient((request) async {
        throw const SocketException('connection reset');
      }),
      hostValidator: (_) => true,
    );
    await expectLater(
      client.get(Uri.parse('https://api.example.com/v1/data')),
      throwsA(isA<NetworkError>()),
    );

    final errors = LogService.I.where(levels: {LogLevel.error});
    expect(errors.length, 1);
    expect(errors.first.message, contains('✗ GET api.example.com'));
    expect(errors.first.message, contains('network'));
    client.close();
  });

  test('запрещённый хост не доходит до транспорта и логируется', () async {
    final client = AppHttpClient(
      client: MockClient((request) async => http.Response('', 200)),
    );
    await expectLater(
      client.get(Uri.parse('https://evil.example.com/steal')),
      throwsA(isA<InvalidLinkError>()),
    );
    // Код ошибки — категория AppError, а не деталь: invalidLink.
    expect(
      LogService.I.where(levels: {LogLevel.error}).first.message,
      contains('invalidLink'),
    );
    client.close();
  });

  test('v0.1.14: каждый hop редиректа — в журнале', () async {
    final client = AppHttpClient(
      client: MockRedirectClient(
        redirects: {
          'https://github.com/oustery/dazed/releases/download/v0.1.14/x.json':
              'https://objects.githubusercontent.com/s3/x.json',
        },
        finalBodies: {'https://objects.githubusercontent.com/s3/x.json': '{}'},
      ),
      hostValidator: (_) => true,
    );
    final resp = await client.get(
      Uri.parse(
        'https://github.com/oustery/dazed/releases/download/v0.1.14/x.json',
      ),
    );
    expect(resp.status, 200);

    // Hop-запись: статус редиректа и хоп-цель видимы (прежде невидимы).
    final messages = LogService.I.entries.map((e) => e.message).toList();
    expect(
      messages.any((m) => m.contains('↪ 301 → objects.githubusercontent.com')),
      isTrue,
      reason: messages.join(' | '),
    );
    client.close();
  });
}

/// Копия мока редиректов из app_http_test (одна на файл тестов).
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
