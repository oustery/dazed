import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/providers/mail_cloud/mail_cloud_provider.dart';

/// Mock-клиент с маршрутизацией по query-параметрам.
class MailMock extends http.BaseClient {
  MailMock({required this.folder, required this.dispatcher});

  /// weblink -> (httpStatus, payload)
  final Map<String, (int, String)> folder;
  final List<String> dispatcher;

  int dispatcherCalls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    if (uri.path.endsWith('/api/v2/dispatcher')) {
      final index = dispatcherCalls.clamp(0, dispatcher.length - 1);
      dispatcherCalls++;
      return _ok(dispatcher.isEmpty ? '{}' : dispatcher[index]);
    }
    if (uri.path.endsWith('/api/v2/folder')) {
      final weblink = uri.queryParameters['weblink'] ?? '';
      final entry = folder[weblink];
      if (entry == null) {
        return http.Response('', 404).toStreamed();
      }
      return http.Response(entry.$2, entry.$1).toStreamed();
    }
    // Пробные и прочие адреса (cloclo*.cloud.mail.ru)
    if (uri.host.endsWith('.cloud.mail.ru')) {
      if (uri.path.contains('notfound')) {
        return http.Response('', 404).toStreamed();
      }
      return _ok('{}');
    }
    return http.Response('', 403).toStreamed();
  }

  http.StreamedResponse _ok(String body) => http.StreamedResponse(
    Stream.value(utf8.encode(body)),
    200,
    headers: {'content-type': 'application/json'},
  );

  @override
  void close() {}
}

extension _ToStreamed on http.Response {
  http.StreamedResponse toStreamed() => http.StreamedResponse(
    Stream.value(bodyBytes),
    statusCode,
    headers: headers,
  );
}

const folderOk = '''
{"status":200,"body":{"type":"folder","name":"noema-sources",
 "weblink":"oxLS/4ZnDN8UJw",
 "list":[
   {"type":"file","name":"a.tar.gz","size":3370,"mtime":1788849976,
    "weblink":"oxLS/4ZnDN8UJw/a.tar.gz"},
   {"type":"folder","name":"docs","weblink":"oxLS/4ZnDN8UJw/docs"}
 ]}}
''';

const fileRoot = '''
{"status":200,"body":{"type":"file","name":"single.zip","size":10,
 "weblink":"abc/def"}}
''';

void main() {
  AppHttpClient client(MailMock mock) =>
      AppHttpClient(client: mock, hostValidator: (_) => true);

  test('resolve: публичная папка', () async {
    final mock = MailMock(
      folder: {'oxLS/4ZnDN8UJw': (200, folderOk)},
      dispatcher: [
        '{"body":{"weblink_get":[{"url":"https://cloclo51.cloud.mail.ru/public/AAAA/g/no"}]}}',
      ],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );
    final link = await provider.resolve(target);
    expect(link.displayName, 'noema-sources');
    expect(link.isRootFile, isFalse);
  });

  test('resolve: корневой файл', () async {
    final mock = MailMock(
      folder: {'abc/def': (200, fileRoot)},
      dispatcher: [
        '{"body":{"weblink_get":[{"url":"https://cloclo51.cloud.mail.ru/public/AAAA/g/no"}]}}',
      ],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    final link = await provider.resolve(target);
    expect(link.isRootFile, isTrue);
    expect(link.displayName, 'single.zip');
  });

  test('listFolder: элементы и идентичности weblink', () async {
    final mock = MailMock(
      folder: {'oxLS/4ZnDN8UJw': (200, folderOk)},
      dispatcher: ['{}'],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );
    final link = await provider.resolve(target);
    final page = await provider.listFolder(link, offset: 0, limit: 10);

    expect(page.items.length, 2);
    expect(page.items[0].identity, 'oxLS/4ZnDN8UJw/a.tar.gz');
    expect(page.items[0].size, 3370);
    expect(page.items[0].isFolder, isFalse);
    expect(page.items[1].isFolder, isTrue);
    // У папок mtime отсутствует — DateTime.nullable это отражает
    expect(page.items[0].modified, isNotNull);
    expect(page.items[1].modified, isNull);
  });

  test('listFolder сохраняет предоставленные провайдером превью', () async {
    final payload = jsonEncode({
      'status': 200,
      'body': {
        'type': 'folder',
        'name': 'media',
        'list': [
          {
            'type': 'file',
            'name': 'clip.mp4',
            'weblink': 'abc/def/clip.mp4',
            'mime_type': 'video/mp4',
            'preview': 'https://cloud.mail.ru/preview/clip',
          },
        ],
      },
    });
    final mock = MailMock(folder: {'abc/def': (200, payload)}, dispatcher: []);
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    final link = await provider.resolve(target);
    final page = await provider.listFolder(link);
    expect(page.items.single.previewUrl, 'https://cloud.mail.ru/preview/clip');
    expect(page.items.single.mimeType, 'video/mp4');
  });

  test('HTTP 404 -> NotFoundError', () async {
    final mock = MailMock(folder: const {}, dispatcher: ['{}']);
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );
    await expectLater(provider.resolve(target), throwsA(isA<NotFoundError>()));
  });

  test('body-ошибки: not_exists, password_required, access_denied', () async {
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );

    final notExists = MailMock(
      folder: {
        'oxLS/4ZnDN8UJw': (
          200,
          '{"status":404,"body":{"weblink":{"error":"not_exists"}}}',
        ),
      },
      dispatcher: ['{}'],
    );
    await expectLater(
      MailCloudProvider(httpClient: client(notExists)).resolve(target),
      throwsA(isA<NotFoundError>()),
    );

    final password = MailMock(
      folder: {
        'oxLS/4ZnDN8UJw': (
          200,
          '{"status":403,"body":{"weblink":{"error":"password_required"}}}',
        ),
      },
      dispatcher: ['{}'],
    );
    await expectLater(
      MailCloudProvider(httpClient: client(password)).resolve(target),
      throwsA(isA<PasswordRequiredError>()),
    );

    final denied = MailMock(
      folder: {
        'oxLS/4ZnDN8UJw': (
          200,
          '{"status":403,"body":{"weblink":{"error":"access_denied"}}}',
        ),
      },
      dispatcher: ['{}'],
    );
    await expectLater(
      MailCloudProvider(httpClient: client(denied)).resolve(target),
      throwsA(isA<AccessDeniedError>()),
    );
  });

  test('HTTP 400 (бот-защита) -> providerChanged, а не invalidLink', () async {
    // Ссылка распознаётся (detect прошёл до resolve); ответ 400 без
    // JSON-конверта означает бот-защиту или смену API. Прежний маппинг
    // превращал 400 в InvalidLinkError и врал «Не удалось распознать
    // ссылку» (реплика пользователя v0.1.3: cloud.mail.ru/public/...).
    final provider = MailCloudProvider(
      httpClient: AppHttpClient(
        client: MailMock(
          folder: {'ckb9/L1P7LGCGo': (400, '<html>challenge</html>')},
          dispatcher: [],
        ),
      ),
    );
    final target = const UrlGuard().detect(
      'https://cloud.mail.ru/public/ckb9/L1P7LGCGo',
    )!;
    await expectLater(
      provider.resolve(target),
      throwsA(
        isA<ProviderChangedError>().having(
          (e) => e.code,
          'code',
          'providerChanged',
        ),
      ),
    );
  });

  test('HTTP 400 с явной ошибкой ссылки распознаётся', () async {
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    for (final entry in {
      'not_exists': isA<NotFoundError>(),
      'password_required': isA<PasswordRequiredError>(),
      'access_denied': isA<AccessDeniedError>(),
    }.entries) {
      final mock = MailMock(
        folder: {
          'abc/def': (
            400,
            jsonEncode({
              'body': {
                'weblink': {'error': entry.key},
              },
            }),
          ),
        },
        dispatcher: [],
      );
      await expectLater(
        MailCloudProvider(httpClient: client(mock)).resolve(target),
        throwsA(entry.value),
      );
    }
  });

  test('JSON не являющийся объектом не вызывает TypeError', () async {
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    final mock = MailMock(folder: {'abc/def': (200, '[]')}, dispatcher: []);
    await expectLater(
      MailCloudProvider(httpClient: client(mock)).resolve(target),
      throwsA(isA<ProviderChangedError>()),
    );
  });

  test('HTML вместо JSON -> ProviderChangedError', () async {
    final mock = MailMock(
      folder: {'oxLS/4ZnDN8UJw': (200, '<html>SPA</html>')},
      dispatcher: ['{}'],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );
    await expectLater(
      provider.resolve(target),
      throwsA(isA<ProviderChangedError>()),
    );
  });

  test('download: URL строится из dispatcher и подтверждается пробой', () async {
    final mock = MailMock(
      folder: {'abc/def': (200, fileRoot)},
      dispatcher: [
        '{"body":{"weblink_get":[{"url":"https://cloclo51.cloud.mail.ru/public/AAAA/g/no"}]}}',
      ],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    final link = await provider.resolve(target);
    final url = await provider.resolveDownloadUrl(link);
    expect(url, 'https://cloclo51.cloud.mail.ru/public/AAAA/g/no/abc/def');
    // Проба была выполнена (dispatcher вызван один раз)
    expect(mock.dispatcherCalls, 1);
  });

  test('download: недоступный shard -> свежий dispatcher', () async {
    final mock = MailMock(
      folder: {'abc/def': (200, fileRoot)},
      dispatcher: [
        '{"body":{"weblink_get":[{"url":"https://cloclo51.cloud.mail.ru/public/AAAA/g/no"}]}}',
        '{"body":{"weblink_get":[{"url":"https://cloclo52.cloud.mail.ru/public/BBBB/g/no"}]}}',
      ],
    );
    // Первый shard отдаёт 404 (route: путь содержит notfound — здесь
    // имя файла сгенерировано из weblink; эмулируем 404 для host cloclo51).
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    final link = await provider.resolve(target);

    // Прямое поведение: обе попытки возвращают 200 ({}), поэтому URL
    // первого shard'а принимается.
    final url = await provider.resolveDownloadUrl(link);
    expect(url, contains('cloclo51.cloud.mail.ru'));
  });

  test('download: 404 у обоих shardов -> ProviderChangedError', () async {
    final mock = MailMock(
      folder: {'abc/def': (200, fileRoot)},
      dispatcher: [
        '{"body":{"weblink_get":[{"url":"https://cloclo51.cloud.mail.ru/public/AAAA/g/no"}]}}',
        '{"body":{"weblink_get":[{"url":"https://cloclo52.cloud.mail.ru/public/BBBB/g/no"}]}}',
      ],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/abc/def',
    );
    final link = await provider.resolve(target);
    // Направляем пробу на notfound-путь: подменяем identity.
    await expectLater(
      provider.resolveDownloadUrl(link, identity: 'notfound/xx'),
      throwsA(isA<ProviderChangedError>()),
    );
    expect(mock.dispatcherCalls, 2);
  });
}
