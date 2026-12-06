import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/core/security/url_guard.dart';

void main() {
  const guard = UrlGuard();

  group('detect: Яндекс Диск', () {
    test('папка /d/<key>', () {
      final t = guard.detect('https://disk.yandex.ru/d/AbC123_-x');
      expect(t, isNotNull);
      expect(t!.provider, ProviderId.yandexDisk);
      expect(t.kind, LinkKind.folder);
      expect(t.publicId, 'https://disk.yandex.ru/d/AbC123_-x');
    });

    test('файл /i/<key> на yadi.sk', () {
      final t = guard.detect('https://yadi.sk/i/AbC123_-x');
      expect(t, isNotNull);
      expect(t!.kind, LinkKind.file);
      expect(t.normalizedUrl, 'https://yadi.sk/i/AbC123_-x');
    });

    test('верхний регистр схемы/хоста нормализуется', () {
      final t = guard.detect('HTTPS://DISK.YANDEX.RU/d/abc');
      expect(t, isNotNull);
      expect(t!.provider, ProviderId.yandexDisk);
    });

    test('лишние пути отклоняются', () {
      expect(guard.detect('https://disk.yandex.ru/d/abc/extra'), isNull);
      expect(guard.detect('https://disk.yandex.ru/i/'), isNull);
      expect(guard.detect('https://disk.yandex.ru/disk/abc'), isNull);
    });
  });

  group('detect: Облако Mail.ru', () {
    test('публичная папка /public/seg1/seg2', () {
      final t = guard.detect('https://cloud.mail.ru/public/oxLS/4ZnDN8UJw');
      expect(t, isNotNull);
      expect(t!.provider, ProviderId.mailCloud);
      expect(t.publicId, 'oxLS/4ZnDN8UJw');
    });

    test('weblink с вложенным путём декодируется', () {
      final t = guard.detect(
        'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw/folder%20x/file.txt',
      );
      expect(t, isNotNull);
      expect(t!.publicId, 'oxLS/4ZnDN8UJw/folder x/file.txt');
    });

    test('traversal и слэши в сегментах отклоняются', () {
      expect(guard.detect('https://cloud.mail.ru/public/../etc'), isNull);
      expect(
        guard.detect('https://cloud.mail.ru/public/oxLS/..%2f..%2fetc'),
        isNull,
      );
      expect(guard.detect('https://cloud.mail.ru/public/a%2Fb/c'), isNull);
    });

    test('короткая ссылка без второго сегмента отклоняется', () {
      expect(guard.detect('https://cloud.mail.ru/public/oxLS'), isNull);
    });
  });

  group('detect: запреты безопасности', () {
    test('http запрещён', () {
      expect(guard.detect('http://disk.yandex.ru/d/abc'), isNull);
    });

    test('другие хосты запрещены', () {
      expect(guard.detect('https://evil.example.com/d/abc'), isNull);
      expect(guard.detect('https://cloud.mail.ru.evil.com/public/a/b'), isNull);
    });

    test('userinfo запрещён', () {
      expect(guard.detect('https://user@disk.yandex.ru/d/abc'), isNull);
    });

    test('нестандартный порт запрещён', () {
      expect(guard.detect('https://disk.yandex.ru:8443/d/abc'), isNull);
    });

    test('IP-литерал и localhost запрещены', () {
      expect(guard.detect('https://127.0.0.1/d/abc'), isNull);
      expect(guard.detect('https://10.0.0.1/d/abc'), isNull);
      expect(guard.detect('https://[::1]/d/abc'), isNull);
    });

    test('фрагменты запрещены', () {
      expect(guard.detect('https://disk.yandex.ru/d/abc#fragment'), isNull);
    });

    test('пустая и слишком длинная строка', () {
      expect(guard.detect(''), isNull);
      expect(guard.detect('x' * 3000), isNull);
    });
  });

  group('isAllowedDataHost', () {
    test('CDN Яндекса разрешён', () {
      expect(
        guard.isAllowedDataHost(
          Uri.parse('https://downloader.dst.yandex.ru/disk/abc'),
        ),
        isTrue,
      );
    });

    test('CDN Mail.ru разрешён', () {
      expect(
        guard.isAllowedDataHost(
          Uri.parse('https://cloclo51.cloud.mail.ru/public/abc/g/no'),
        ),
        isTrue,
      );
      expect(
        guard.isAllowedDataHost(
          Uri.parse('https://cloclo3.datacloudmail.ru/weblink/get/0/1/a/b'),
        ),
        isTrue,
      );
    });

    test('произвольные хосты запрещены', () {
      expect(
        guard.isAllowedDataHost(Uri.parse('https://evil.example.com/x')),
        isFalse,
      );
      expect(
        guard.isAllowedDataHost(Uri.parse('http://cloclo51.cloud.mail.ru/x')),
        isFalse,
      );
      expect(
        guard.isAllowedDataHost(Uri.parse('https://127.0.0.1:8080/x')),
        isFalse,
      );
    });
  });

  test('requireLink выбрасывает InvalidLinkError', () {
    expect(
      () => guard.requireLink('https://example.com/'),
      throwsA(isA<Exception>()),
    );
    expect(
      () => guard.requireLink('https://disk.yandex.ru/d/abc'),
      returnsNormally,
    );
  });
}
