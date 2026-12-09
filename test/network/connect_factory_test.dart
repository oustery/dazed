import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/network/connect_factory.dart';

void main() {
  test('orderAddresses ставит IPv4 перед IPv6', () {
    final v6a = InternetAddress('2001:db8::1', type: InternetAddressType.IPv6);
    final v4a = InternetAddress(
      '93.184.216.34',
      type: InternetAddressType.IPv4,
    );
    final v6b = InternetAddress('2001:db8::2', type: InternetAddressType.IPv6);
    final v4b = InternetAddress('198.51.100.7', type: InternetAddressType.IPv4);

    final ordered = orderAddresses([v6a, v6b, v4a, v4b]);

    expect(ordered.length, 4);
    // Все IPv4 идут первой группой.
    expect(
      ordered.take(2).map((a) => a.type),
      everyElement(InternetAddressType.IPv4),
    );
    expect(
      ordered.skip(2).map((a) => a.type),
      everyElement(InternetAddressType.IPv6),
    );
    // Относительный порядок внутри группы сохранён (стабильная сортировка).
    expect(ordered.first.address, '93.184.216.34');
    expect(ordered[1].address, '198.51.100.7');
    expect(ordered[2].address, '2001:db8::1');
  });

  test('orderAddresses: пустой список и только IPv6', () {
    expect(orderAddresses(const []), isEmpty);
    final v6 = InternetAddress('2001:db8::9', type: InternetAddressType.IPv6);
    expect(orderAddresses([v6]), [v6]);
  });

  // v0.1.15: регресс корневого бага plaintext-на-443. Прежняя фабрика
  // отдавала raw-сокет и HttpClient не поднимал TLS → весь https шёл
  // открытым текстом (полевой лог v0.1.14: «The plain HTTP request was
  // sent to HTTPS port»). Probe-сервер фиксирует первый байт входящих
  // данных: 0x16 — TLS ClientHello; мусор в ответ детерминированно
  // роняет рукопожатие честного TLS-клиента (TlsException).
  group('connectToAddresses: TLS — обязанность фабрики (v0.1.15)', () {
    test(
      'secure=true: клиент отправляет ClientHello и падает на мусоре',
      () async {
        final firstByte = <int>[];
        final gotData = Completer<void>();
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final sub = server.listen((socket) {
          socket.listen((data) {
            if (firstByte.isEmpty) {
              firstByte.addAll(data.take(3));
              if (!gotData.isCompleted) gotData.complete();
            }
            // Любой вход: отвечаем не-TLS мусором — TLS-клиент обязан
            // завершиться ошибкой рукопожатия, а не «проглотить» ответ.
            socket.add(utf8.encode('HTTP/1.1 400 Bad Request\r\n\r\n'));
          });
        });
        try {
          await expectLater(
            connectToAddresses(
              [InternetAddress.loopbackIPv4],
              server.port,
              secure: true,
              tlsHost: 'localhost',
            ),
            throwsA(isA<TlsException>()),
          );
          await gotData.future.timeout(const Duration(seconds: 5));
          // 0x16 — тип записи TLS Handshake: доказательство, что клиент
          // инициировал TLS, а не отправил plain-запрос (прежний баг).
          expect(
            firstByte.first,
            0x16,
            reason: 'первый байт не ClientHello: $firstByte',
          );
        } finally {
          await sub.cancel();
          await server.close();
        }
      },
    );

    test('secure=false: plain-подключение, данные идут как есть', () async {
      final received = <int>[];
      final gotData = Completer<void>();
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((socket) {
        socket.listen((data) {
          received.addAll(data);
          if (!gotData.isCompleted) gotData.complete();
          socket.add(utf8.encode('PONG'));
        });
      });
      try {
        final task = await connectToAddresses(
          [InternetAddress.loopbackIPv4],
          server.port,
          secure: false,
        );
        final socket = await task.socket;
        socket.add(utf8.encode('PING'));
        await gotData.future.timeout(const Duration(seconds: 5));
        expect(received, utf8.encode('PING'));
        socket.destroy();
      } finally {
        await sub.cancel();
        await server.close();
      }
    });
  });
}
