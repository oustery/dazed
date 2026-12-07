import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/redirect_policy.dart';

/// R-09 (итерация «Качество кода»): чистая политика редиректов — табличные
/// тесты без сети. Правила без изменений с v0.1.0: только https-хосты из
/// белого списка, Location обязателен, лимит хопов.
bool allowAll(Uri _) => true;
bool allowOnlyData(Uri uri) => uri.host == 'disk.example.net';

Uri uriOf(String url) => Uri.parse(url);

void main() {
  group('RedirectPolicy.next: разрешённые переходы', () {
    test('валидный https-редирект на доверенный хост — следуем', () {
      const policy = RedirectPolicy(
        maxRedirects: 5,
        hostAllowed: allowOnlyData,
      );
      final decision = policy.next(
        uriOf('https://disk.example.net/start'),
        302,
        'https://disk.example.net/next',
        0,
      );
      expect(decision, isA<RedirectFollow>());
      expect(
        (decision as RedirectFollow).target.toString(),
        'https://disk.example.net/next',
      );
    });

    test('относительный Location резолвится от URL текущего хопа', () {
      const policy = RedirectPolicy(
        maxRedirects: 5,
        hostAllowed: allowOnlyData,
      );
      final decision = policy.next(
        uriOf('https://disk.example.net/a/b'),
        301,
        '../c/d',
        1,
      );
      expect(
        (decision as RedirectFollow).target.toString(),
        'https://disk.example.net/c/d',
      );
    });

    test('Location нормализуется (path-трейлинг)', () {
      const policy = RedirectPolicy(maxRedirects: 5, hostAllowed: allowAll);
      final decision = policy.next(
        uriOf('https://cdn.example.net/x'),
        302,
        'https://cdn.example.net/a/../b/./c',
        0,
      );
      expect(
        (decision as RedirectFollow).target.toString(),
        'https://cdn.example.net/b/c',
      );
    });
  });

  group('RedirectPolicy.next: запрещённые переходы', () {
    const policy = RedirectPolicy(maxRedirects: 5, hostAllowed: allowOnlyData);

    NetworkError decisionError(RedirectDecision d) => (d as RedirectStop).error;

    test('без Location — ошибка', () {
      final d = policy.next(uriOf('https://disk.example.net/'), 302, null, 0);
      expect(decisionError(d).detail, 'redirect-without-location:302');
    });

    test('пустой Location — ошибка', () {
      final d = policy.next(uriOf('https://disk.example.net/'), 302, '', 0);
      expect(decisionError(d).detail, 'redirect-without-location:302');
    });

    test('битый Location — ошибка', () {
      final d = policy.next(
        uriOf('https://disk.example.net/'),
        302,
        'ht%tp://[bad',
        0,
      );
      expect(decisionError(d).detail, 'bad-redirect-location');
    });

    test('http-переход запрещён даже на доверенный хост', () {
      final d = policy.next(
        uriOf('https://disk.example.net/'),
        302,
        'http://disk.example.net/next',
        0,
      );
      expect(decisionError(d).detail, 'redirect-to-disallowed-host');
    });

    test('недоверенный хост запрещён', () {
      final d = policy.next(
        uriOf('https://disk.example.net/'),
        302,
        'https://evil.example.org/next',
        0,
      );
      expect(decisionError(d).detail, 'redirect-to-disallowed-host');
    });

    test('последний разрешённый хоп с 3xx — too-many-redirects', () {
      final d = policy.next(
        uriOf('https://disk.example.net/'),
        302,
        'https://disk.example.net/next',
        5,
      );
      expect(decisionError(d).detail, 'too-many-redirects');
    });

    test('на границе лимита хоп ещё разрешён', () {
      final d = policy.next(
        uriOf('https://disk.example.net/'),
        302,
        'https://disk.example.net/next',
        4,
      );
      expect(d, isA<RedirectFollow>());
    });
  });
}
