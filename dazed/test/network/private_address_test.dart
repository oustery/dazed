import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/network/connect_factory.dart';

/// R-11 (итерация «Надёжность»): резолвнутые приватные/зарезервированные
/// адреса отбрасываются до подключения — подменённый DNS-ответ (rebinding)
/// не выводит соединение в локальную сеть даже для легального имени хоста.
void main() {
  group('isPrivateAddress', () {
    test('IPv4: приватные и зарезервированные диапазоны', () {
      final private = [
        '127.0.0.1', // loopback
        '10.1.2.3', // RFC1918 10/8
        '172.16.0.1', // RFC1918 172.16/12 (нижняя граница)
        '172.31.255.254', // RFC1918 172.16/12 (верхняя граница)
        '192.168.1.1', // RFC1918 192.168/16
        '169.254.3.4', // link-local
        '100.64.0.1', // CGNAT 100.64/10 (нижняя)
        '100.127.255.254', // CGNAT (верхняя)
        '0.0.0.0', // any
      ];
      for (final addr in private) {
        expect(
          isPrivateAddress(
            InternetAddress(addr, type: InternetAddressType.IPv4),
          ),
          isTrue,
          reason: '$addr должен считаться приватным',
        );
      }
    });

    test('IPv4: публичные адреса не помечаются приватными', () {
      final public = [
        '8.8.8.8',
        '142.250.74.14',
        '93.184.216.34',
        '172.32.0.1', // за пределами 172.16/12
        '100.128.0.1', // за пределами CGNAT 100.64/10
        '100.63.255.254', // ниже CGNAT — публичный блок 100/8
        '198.51.100.7',
      ];
      for (final addr in public) {
        expect(
          isPrivateAddress(
            InternetAddress(addr, type: InternetAddressType.IPv4),
          ),
          isFalse,
          reason: '$addr не должен считаться приватным',
        );
      }
    });

    test('IPv6: loopback, link-local и ULA приватные', () {
      final private = ['::1', 'fe80::1', 'febf::1', 'fc00::1', 'fd12:3456::1'];
      for (final addr in private) {
        expect(
          isPrivateAddress(
            InternetAddress(addr, type: InternetAddressType.IPv6),
          ),
          isTrue,
          reason: '$addr должен считаться приватным',
        );
      }
    });

    test('IPv6: глобальные адреса публичные', () {
      final public = ['2001:db8::1', '2606:4700::1111', '2a02:6b8::2'];
      for (final addr in public) {
        expect(
          isPrivateAddress(
            InternetAddress(addr, type: InternetAddressType.IPv6),
          ),
          isFalse,
          reason: '$addr не должен считаться приватным',
        );
      }
    });
  });
}
