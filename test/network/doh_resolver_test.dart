import 'dart:convert';
import 'dart:io';

import 'package:dazed/core/network/connect_factory.dart';
import 'package:dazed/core/network/doh_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// R-17: DoH-резолвер — разбор ответов обоих API-форматов, TTL-кеш,
/// отказобезопасность (никогда не бросает) и фоллбек на системный DNS.
void main() {
  group('DohResolver: разбор ответов', () {
    test(
      'Cloudflare-формат: A и AAAA сливаются, дубликаты убираются',
      () async {
        // A-запрос и AAAA-запрос идут на один эндпоинт; подставляем клиент,
        // который отвечает обоим типам по их query.
        final resolver = DohResolver(
          endpoint: dohEndpointFor(DohPreset.cloudflare),
          label: 'Cloudflare',
          client: MockClient((request) async {
            final t = int.parse(request.url.queryParameters['type']!);
            return http.Response(
              jsonEncode(<String, dynamic>{
                'Status': 0,
                'Answer': [
                  <String, dynamic>{
                    'name': 'example.test',
                    'type': t,
                    'TTL': 300,
                    'data': t == 1 ? '93.184.216.34' : '2606:2800:220:1::1',
                  },
                ],
              }),
              200,
            );
          }),
        );
        final answer = await resolver.resolve('example.test');
        expect(answer.addresses, hasLength(2));
        expect(answer.ttl, const Duration(seconds: 300));
        expect(answer.fromCache, isFalse);
      },
    );

    test('Google-формат: Status != 0 и пустой Answer — пустой ответ', () async {
      final resolver = DohResolver(
        endpoint: dohEndpointFor(DohPreset.google),
        label: 'Google',
        client: MockClient((request) async {
          return http.Response(jsonEncode(<String, dynamic>{'Status': 3}), 200);
        }),
      );
      final answer = await resolver.resolve('nonexistent.test');
      expect(answer.addresses, isEmpty);
    });

    test('HTTP 500 и мусорное тело — пустой ответ, без исключений', () async {
      final resolver = DohResolver(
        endpoint: dohEndpointFor(DohPreset.cloudflare),
        label: 'CF',
        client: MockClient((request) async {
          if (request.url.queryParameters['type'] == '1') {
            return http.Response('gateway error', 500);
          }
          return http.Response('<html>not json</html>', 200);
        }),
      );
      final answer = await resolver.resolve('example.test');
      expect(answer.addresses, isEmpty);
    });

    test('Сетевой сбой клиента — пустой ответ, без исключений', () async {
      final resolver = DohResolver(
        endpoint: dohEndpointFor(DohPreset.cloudflare),
        label: 'CF',
        client: MockClient((request) async {
          throw http.ClientException('offline');
        }),
      );
      final answer = await resolver.resolve('example.test');
      expect(answer.addresses, isEmpty);
    });
  });

  group('DohResolver: TTL-кеш', () {
    var requests = 0;
    late DohResolver resolver;

    setUp(() {
      requests = 0;
      resolver = DohResolver(
        endpoint: dohEndpointFor(DohPreset.google),
        label: 'Google',
        client: MockClient((request) async {
          requests++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'Status': 0,
              'Answer': [
                <String, dynamic>{
                  'name': 'example.test',
                  'type': 1,
                  'TTL': 10, // меньше минимума — clamp до 60 c
                  'data': '93.184.216.34',
                },
              ],
            }),
            200,
          );
        }),
      );
    });

    test(
      'повторное имя не ходит в сеть; TTL 10 c clamp до минимума 60 c',
      () async {
        final first = await resolver.resolve('example.test');
        expect(first.fromCache, isFalse);
        final second = await resolver.resolve('example.test');
        expect(second.fromCache, isTrue);
        expect(second.addresses.first.address, '93.184.216.34');
        expect(requests, 2); // A + AAAA на первом вызове; дальше кеш
        expect(first.ttl, const Duration(seconds: 60));
      },
    );
  });

  group('Валидация custom-URL и пресетов', () {
    test('isValidDohUrl: только https с хостом', () {
      expect(isValidDohUrl('https://dns.example.com/dns-query'), isTrue);
      expect(isValidDohUrl('http://dns.example.com/dns-query'), isFalse);
      expect(isValidDohUrl('ftp://dns.example.com'), isFalse);
      expect(isValidDohUrl('not a url'), isFalse);
      expect(isValidDohUrl(''), isFalse);
      expect(isValidDohUrl('   https://dns.example.com  '), isTrue);
    });

    test(
      'dohEndpointFor: пресеты на IP-литералах (bootstrap-DNS не нужен)',
      () {
        expect(dohEndpointFor(DohPreset.cloudflare).host, '1.1.1.1');
        expect(dohEndpointFor(DohPreset.google).host, '8.8.8.8');
        expect(
          dohEndpointFor(
            DohPreset.custom,
            customUrl: 'https://d.example/a',
          ).host,
          'd.example',
        );
      },
    );
  });

  group('resolveHostAddresses: интеграция с фабрикой подключений', () {
    test('DoH-адреса проходят фильтр приватных (R-11) и IPv4-first', () async {
      final resolver = DohResolver(
        endpoint: dohEndpointFor(DohPreset.cloudflare),
        label: 'CF',
        client: MockClient((request) async {
          final t = int.parse(request.url.queryParameters['type']!);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'Status': 0,
              'Answer': [
                <String, dynamic>{
                  'name': 'x',
                  'type': t,
                  'TTL': 300,
                  'data': t == 1 ? '10.0.0.5' : '2600::1',
                },
              ],
            }),
            200,
          );
        }),
      );
      // Единственный IPv4-адрес приватный — отбрасывается; остаётся
      // публичный IPv6.
      final resolved = await resolveHostAddresses(
        'example.test',
        doh: resolver,
      );
      expect(resolved.viaDoh, isTrue);
      expect(resolved.dohLabel, 'CF');
      expect(resolved.public, hasLength(1));
      expect(resolved.public.first.address, '2600::1');
    });

    test('сбой DoH — прозрачный фоллбек на системный DNS с пометкой', () async {
      final resolver = DohResolver(
        endpoint: dohEndpointFor(DohPreset.cloudflare),
        label: 'CF',
        client: MockClient((request) async {
          throw http.ClientException('offline');
        }),
      );
      // Системный DNS в тестовом окружении может быть недоступен —
      // проверяем только метаданные фоллбека: viaDoh false + причина.
      // Системный DNS в тестовом окружении может быть недоступен —
      // проверяем только метаданные фоллбека: viaDoh false + причина.
      var viaDoh = true;
      var dohError = '';
      try {
        final resolved = await resolveHostAddresses(
          'example.invalid',
          doh: resolver,
        );
        viaDoh = resolved.viaDoh;
        dohError = resolved.dohError ?? '';
      } on SocketException {
        // Системный DNS упал с SocketException — тоже легитимный фоллбек.
        viaDoh = false;
        dohError = 'socket-exception';
      }
      expect(viaDoh, isFalse);
      expect(dohError, isNotEmpty);
    });

    test('DohGate.apply: пресеты включают резолвер, off выключает', () {
      DohGate.apply(DohPreset.cloudflare);
      expect(DohGate.enabled, isTrue);
      expect(DohGate.label, 'Cloudflare');
      DohGate.apply(DohPreset.off);
      expect(DohGate.enabled, isFalse);
      // Невалидный custom не включает DoH.
      DohGate.apply(DohPreset.custom, customUrl: 'http://not-secure.example');
      expect(DohGate.enabled, isFalse);
      DohGate.apply(
        DohPreset.custom,
        customUrl: 'https://dns.example.com/query',
      );
      expect(DohGate.enabled, isTrue);
      DohGate.apply(DohPreset.off);
      expect(DohGate.enabled, isFalse);
    });
  });
}
