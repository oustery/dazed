import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/transport_fallback.dart';

/// R-09 (итерация «Качество кода»): стратегия фоллбека транспорта —
/// одна повторная попытка простым клиентом при транспортном сбое фабрики,
/// запоминание «фабрика вредит».
http.Response ok() => http.Response('ok', 200);

Future<http.StreamedResponse> streamed(http.Response r) async =>
    http.StreamedResponse(
      http.ByteStream.fromBytes(r.bodyBytes),
      r.statusCode,
      headers: r.headers,
    );

void main() {
  test('успех первичной попытки — фоллбек не запускается', () async {
    final fallback = TransportFallback();
    var plainCalls = 0;
    final response = await fallback.send(
      withPrimary: () async => streamed(ok()),
      withPlain: () async {
        plainCalls++;
        return streamed(ok());
      },
    );
    expect(response.statusCode, 200);
    expect(plainCalls, 0);
    expect(fallback.plainPreferred, isFalse);
  });

  test('транспортный сбой → одна попытка простым → запоминание', () async {
    final fallback = TransportFallback();
    var primaryCalls = 0;
    final response = await fallback.send(
      withPrimary: () async {
        primaryCalls++;
        throw const NetworkError('transport: SocketException');
      },
      withPlain: () async => streamed(ok()),
    );
    expect(response.statusCode, 200);
    expect(primaryCalls, 1);
    expect(fallback.plainPreferred, isTrue);
  });

  test('чистый timeout тоже считается транспортным сбоем', () async {
    final fallback = TransportFallback();
    final response = await fallback.send(
      withPrimary: () async => throw const NetworkError('timeout'),
      withPlain: () async => streamed(ok()),
    );
    expect(response.statusCode, 200);
    expect(fallback.plainPreferred, isTrue);
  });

  test('нетранспортная ошибка (запрещённый хост) — без фоллбека', () async {
    final fallback = TransportFallback();
    var plainCalls = 0;
    await expectLater(
      fallback.send(
        withPrimary: () async =>
            throw const InvalidLinkError('host-not-allowed'),
        withPlain: () async {
          plainCalls++;
          return streamed(ok());
        },
      ),
      throwsA(isA<InvalidLinkError>()),
    );
    expect(plainCalls, 0);
    expect(fallback.plainPreferred, isFalse);
  });

  test('после запоминания простой клиент используется сразу', () async {
    final fallback = TransportFallback();
    fallback.reset();
    await fallback.send(
      withPrimary: () async => throw const NetworkError('transport: x'),
      withPlain: () async => streamed(ok()),
    );
    var primaryCalls = 0;
    await fallback.send(
      withPrimary: () async {
        primaryCalls++;
        return streamed(ok());
      },
      withPlain: () async => streamed(ok()),
    );
    expect(primaryCalls, 0);
  });

  test('сбой простого клиента наружу как есть (без повторов)', () async {
    final fallback = TransportFallback();
    await expectLater(
      fallback.send(
        withPrimary: () async => throw const NetworkError('transport: a'),
        withPlain: () async => throw const NetworkError('transport: b'),
      ),
      throwsA(
        isA<NetworkError>().having((e) => e.detail, 'detail', 'transport: b'),
      ),
    );
  });

  test('isTransportish: только transport:* и timeout', () {
    expect(
      TransportFallback.isTransportish(
        const NetworkError('transport: SocketException'),
      ),
      isTrue,
    );
    expect(
      TransportFallback.isTransportish(const NetworkError('timeout')),
      isTrue,
    );
    expect(
      TransportFallback.isTransportish(
        const NetworkError('redirect-to-disallowed-host'),
      ),
      isFalse,
    );
  });
}
