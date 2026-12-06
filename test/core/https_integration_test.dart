import 'dart:io';

import 'package:dazed/core/network/app_http.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('стандартный клиент выполняет проверенный TLS handshake', () async {
    final serverContext = SecurityContext()
      ..useCertificateChain('test/fixtures/localhost-cert.pem')
      ..usePrivateKey('test/fixtures/localhost-key.pem');
    final trustedContext = SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificates('test/fixtures/localhost-cert.pem');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      serverContext,
    );
    final subscription = server.listen((request) async {
      request.response.write('secure');
      await request.response.close();
    });
    try {
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = AppHttpClient(hostValidator: (_) => true);
        try {
          final response = await client.get(
            Uri.parse('https://localhost:${server.port}/'),
            timeout: const Duration(seconds: 5),
          );
          expect(response.status, 200);
          expect(response.bodyText, 'secure');
        } finally {
          client.close();
        }
      }, _TrustedOverrides(trustedContext));
    } finally {
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}

class _TrustedOverrides extends HttpOverrides {
  _TrustedOverrides(this.context);

  final SecurityContext context;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(this.context);
}
