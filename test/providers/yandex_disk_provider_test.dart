import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/yandex_disk/yandex_disk_provider.dart';

const folderJson = '''
{
  "public_key": "https://disk.yandex.ru/d/testkey",
  "name": "test-folder",
  "type": "dir",
  "path": "/",
  "_embedded": {
    "sort": "", "limit": 2, "offset": 0, "total": 3, "path": "/",
    "items": [
      {"name": "sub", "type": "dir", "path": "/sub",
       "public_key": "k1", "created": "2026-01-01T10:00:00Z",
       "modified": "2026-01-02T10:00:00Z"},
      {"name": "photo.png", "type": "file", "path": "/photo.png",
       "preview": "https://downloader.dst.yandex.ru/preview/x",
       "md5": "abc", "mime_type": "image/png", "size": 1234,
       "created": "2026-01-03T10:00:00Z",
       "modified": "2026-01-04T10:00:00Z"}
    ]
  }
}
''';

const linkJson = '''
{"href": "https://downloader.dst.yandex.ru/disk/xyz", "method": "GET", "templated": false}
''';

http.Client mockYandex({Map<String, http.Response Function(Uri)>? handlers}) {
  return MockUriClient(
    handlers ??
        {for (final entry in _defaultHandlers.entries) entry.key: entry.value},
  );
}

final _defaultHandlers = <String, http.Response Function(Uri)>{
  'metadata': (uri) => http.Response(folderJson, 200),
  'download': (uri) => http.Response(linkJson, 200),
};

http.Response Function(Uri) _route(
  Map<String, http.Response Function(Uri)> handlers,
) {
  return (uri) {
    final path = uri.path;
    final isDownload = path.endsWith('/public/resources/download');
    final key = isDownload ? 'download' : 'metadata';
    final handler = handlers[key];
    if (handler == null) return http.Response('{}', 500);
    return handler(uri);
  };
}

class MockUriClient extends http.BaseClient {
  MockUriClient(Map<String, http.Response Function(Uri)> handlers)
    : _handler = _route(handlers);

  final http.Response Function(Uri) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final resp = _handler(request.url);
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
    );
  }

  @override
  void close() {}
}

void main() {
  test('resolve: папка распознаётся', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: mockYandex(),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    final link = await provider.resolve(target);
    expect(link.displayName, 'test-folder');
    expect(link.isRootFile, isFalse);
  });

  test('resolve: одиночный файл', () async {
    final fileJson = jsonDecode(folderJson) as Map<String, dynamic>;
    fileJson['type'] = 'file';
    fileJson.remove('_embedded');
    fileJson['size'] = 100;
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: MockUriClient({
          'metadata': (uri) => http.Response(jsonEncode(fileJson), 200),
          'download': (uri) => http.Response(linkJson, 200),
        }),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink('https://yadi.sk/i/testkey');
    final link = await provider.resolve(target);
    expect(link.isRootFile, isTrue);
  });

  test('listFolder: элементы, пагинация, превью', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: mockYandex(),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    final link = await provider.resolve(target);
    final page = await provider.listFolder(link, offset: 0, limit: 2);

    expect(page.items.length, 2);
    expect(page.total, 3);
    expect(page.hasMore, isTrue);
    expect(page.nextOffset, 2);

    expect(page.items[0].isFolder, isTrue);
    expect(page.items[0].identity, '/sub');
    expect(page.items[1].previewUrl, isNotNull);
    expect(page.items[1].size, 1234);
    expect(page.items[1].modified, isNotNull);
  });

  test('listFolder: передаёт sort и path', () async {
    Uri? captured;
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: MockUriClient({
          'metadata': (uri) {
            captured = uri;
            return http.Response(folderJson, 200);
          },
          'download': (uri) => http.Response(linkJson, 200),
        }),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    final link = await provider.resolve(target);
    await provider.listFolder(
      link,
      itemIdentity: '/sub',
      offset: 10,
      limit: 5,
      sort: const FolderSort(
        FolderSortField.date,
        FolderSortDirection.descending,
      ),
    );
    expect(captured!.queryParameters['path'], '/sub');
    expect(captured!.queryParameters['sort'], '-modified');
    expect(captured!.queryParameters['offset'], '10');
    expect(
      captured!.queryParameters['public_key'],
      'https://disk.yandex.ru/d/testkey',
    );
  });

  test('resolveDownloadUrl: href возвращается', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: mockYandex(),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    final link = await provider.resolve(target);
    final url = await provider.resolveDownloadUrl(link, identity: '/photo.png');
    expect(url, 'https://downloader.dst.yandex.ru/disk/xyz');
  });

  test('404 -> NotFoundError', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: MockUriClient({
          'metadata': (uri) =>
              http.Response(jsonEncode({'error': 'DiskNotFoundError'}), 404),
          'download': (uri) => http.Response('{}', 404),
        }),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    await expectLater(provider.resolve(target), throwsA(isA<NotFoundError>()));
  });

  test('403 -> AccessDeniedError (не пароль)', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: MockUriClient({
          'metadata': (uri) =>
              http.Response('{"error":"AccessDeniedError"}', 403),
          'download': (uri) => http.Response('{}', 403),
        }),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    await expectLater(
      provider.resolve(target),
      throwsA(isA<AccessDeniedError>()),
    );
  });

  test('403 с признаком пароля -> PasswordRequiredError', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: MockUriClient({
          'metadata': (uri) =>
              http.Response('{"error":"AccessDeniedError password"}', 403),
          'download': (uri) => http.Response('{}', 403),
        }),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    await expectLater(
      provider.resolve(target),
      throwsA(isA<PasswordRequiredError>()),
    );
  });

  test('сломанный JSON -> ProviderChangedError', () async {
    final provider = YandexDiskProvider(
      httpClient: AppHttpClient(
        client: MockUriClient({
          'metadata': (uri) => http.Response('<html>oops</html>', 200),
          'download': (uri) => http.Response('{}', 200),
        }),
        hostValidator: (_) => true,
      ),
    );
    final target = const UrlGuard().requireLink(
      'https://disk.yandex.ru/d/testkey',
    );
    await expectLater(
      provider.resolve(target),
      throwsA(isA<ProviderChangedError>()),
    );
  });
}
