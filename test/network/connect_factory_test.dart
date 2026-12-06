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
}
