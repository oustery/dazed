import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/cancellation.dart';

/// R-02 (итерация «Надёжность»): токен отмены долгих операций — обход
/// папок останавливается между запросами, когда экран уже закрыт.
void main() {
  group('CancellationToken', () {
    test('изначально не отменён', () {
      final token = CancellationToken();
      expect(token.isCancelled, isFalse);
      expect(() => token.throwIfCancelled(), returnsNormally);
    });

    test('cancel() делает токен отменённым навсегда', () {
      final token = CancellationToken();
      token.cancel();
      expect(token.isCancelled, isTrue);
      token.cancel();
      expect(token.isCancelled, isTrue);
    });

    test('throwIfCancelled бросает CancelledError после cancel()', () {
      final token = CancellationToken();
      token.cancel();
      expect(token.throwIfCancelled, throwsA(isA<CancelledError>()));
    });

    test('повторные проверки после отмены тоже бросают', () {
      final token = CancellationToken();
      token.cancel();
      expect(token.throwIfCancelled, throwsA(isA<CancelledError>()));
      expect(token.throwIfCancelled, throwsA(isA<CancelledError>()));
    });
  });
}
