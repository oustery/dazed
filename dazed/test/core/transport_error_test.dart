import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/network/app_http.dart';

/// R-04 (итерация «Надёжность»): транспортные ошибки читаемы и при этом
/// не раскрывают ни ссылку, ни хост, ни IP — ссылка трактуется как
/// секрет доступа (раздел 8 плана).
void main() {
  group('describeTransportError', () {
    test('сохраняет класс и сообщение исключения', () {
      final detail = describeTransportError(
        const SocketException('Connection reset by peer', port: 443),
      );
      expect(detail, startsWith('transport:'));
      expect(detail, contains('SocketException'));
      expect(detail, contains('Connection reset by peer'));
    });

    test('вырезает URL целиком', () {
      final detail = describeTransportError(
        StateError(
          'handshake failed for https://disk.yandex.net/secret/path?q=1',
        ),
      );
      expect(detail, isNot(contains('yandex')));
      expect(detail, isNot(contains('https://')));
      expect(detail, contains('handshake failed for'));
    });

    test('вырезает IPv4-литералы', () {
      final detail = describeTransportError(
        const SocketException('Connection refused', address: null),
      );
      // Класс сообщения сам по себе без адресов — проверяем очистку вручную.
      final withAddress = describeTransportError(
        StateError('connect failed address = 93.184.216.34 port = 443'),
      );
      expect(withAddress, isNot(contains('93.184.216.34')));
      expect(detail, isA<String>());
    });

    test('вырезает домены, сохраняя остальной текст', () {
      final detail = describeTransportError(
        StateError('Failed host lookup: cloud.mail.ru'),
      );
      expect(detail, isNot(contains('mail.ru')));
      expect(detail, contains('Failed host lookup:'));
    });

    test('вырезает IPv6-литералы', () {
      final detail = describeTransportError(
        StateError('connect to [2001:db8::1]:443 failed'),
      );
      expect(detail, isNot(contains('2001:db8::1')));
    });

    test('обрезает слишком длинные сообщения', () {
      final detail = describeTransportError(
        StateError('x' * 1000),
        maxLength: 50,
      );
      expect(detail.length, lessThan(70));
      expect(detail, endsWith('…'));
    });

    test('длина по умолчанию ограничена', () {
      final detail = describeTransportError(StateError('y' * 5000));
      expect(detail.length, lessThan(240));
    });
  });

  group('RequestSemaphore (R-23)', () {
    test('не допускает больше max одновременных операций', () async {
      final semaphore = RequestSemaphore(2);
      var active = 0;
      var peak = 0;
      Future<int> task(int value) => semaphore.run(() async {
        active++;
        peak = peak > active ? peak : active;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        active--;
        return value;
      });
      final results = await Future.wait([task(1), task(2), task(3), task(4)]);
      expect(results, [1, 2, 3, 4]);
      expect(peak, 2);
    });

    test('освобождает слот при ошибке операции', () async {
      final semaphore = RequestSemaphore(1);
      // Первая операция падает — слот должен вернуться.
      await expectLater(
        semaphore.run<int>(() async => throw StateError('boom')),
        throwsStateError,
      );
      final ok = await semaphore.run<int>(() async => 42);
      expect(ok, 42);
    });

    test('ждущие операции выполняются в порядке очереди (FIFO)', () async {
      final semaphore = RequestSemaphore(1);
      final order = <int>[];
      Future<void> task(int id) => semaphore.run(() async {
        order.add(id);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      });
      final futures = [1, 2, 3].map(task).toList();
      await Future.wait(futures);
      expect(order, [1, 2, 3]);
    });
  });

  group('AppHttpClient.maxConcurrentGets (R-23)', () {
    test('сериализует GET-запросы при max=1', () async {
      var active = 0;
      var peak = 0;
      final client = AppHttpClient(
        maxConcurrentGets: 1,
        hostValidator: (uri) => uri.host == 'example.test',
        client: MockClient((request) async {
          active++;
          peak = peak > active ? peak : active;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          active--;
          return http.Response('{}', 200);
        }),
      );
      final responses = await Future.wait([
        client.get(Uri.parse('https://example.test/api/1')),
        client.get(Uri.parse('https://example.test/api/2')),
      ]);
      expect(responses.length, 2);
      expect(peak, 1);
    });
  });
}
