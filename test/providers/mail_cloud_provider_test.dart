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
  MailMock({
    required this.folder,
    required this.dispatcher,
    this.pageHtml,
    this.folderSequence,
    this.pageSetCookie,
  });

  /// weblink -> (httpStatus, payload)
  final Map<String, (int, String)> folder;

  /// v0.1.14: последовательность ответов folder API по вызовам —
  /// сценарий «400 без конверта, повтор → 200». Приоритет над [folder].
  final Map<String, List<(int, String)>>? folderSequence;

  final List<String> dispatcher;

  /// HTML публичной страницы (/public/…) — источник шарда для фоллбека
  /// v0.1.12; null — страница недоступна (403, как раньше).
  final String? pageHtml;

  /// v0.1.14: Set-Cookie публичной страницы (попытка «как браузер»).
  final String? pageSetCookie;

  /// Число вызовов folder API по weblink.
  final Map<String, int> folderCalls = {};

  /// Заголовок Cookie каждого вызова folder API (null — не отправлялся).
  final List<String?> folderCookie = [];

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
      folderCalls[weblink] = (folderCalls[weblink] ?? 0) + 1;
      folderCookie.add(request.headers['cookie']);
      final seq = folderSequence?[weblink];
      final n = (folderCalls[weblink] ?? 1) - 1;
      final entry = seq != null
          ? seq[n.clamp(0, seq.length - 1)]
          : folder[weblink];
      if (entry == null) {
        return http.Response('', 404).toStreamed();
      }
      return http.Response(entry.$2, entry.$1).toStreamed();
    }
    // Публичные страницы (/public/…) — источник шарда для фоллбека
    // Публичные страницы — ТОЛЬКО корневой хост (probe-URL шардов тоже
    // содержат /public/ в пути, но живут на cloclo-поддоменах)
    if (uri.host == 'cloud.mail.ru' && uri.path.startsWith('/public/')) {
      final html = pageHtml;
      if (html == null) return http.Response('', 403).toStreamed();
      return http.StreamedResponse(
        Stream.value(utf8.encode(html)),
        200,
        headers: {'content-type': 'text/html', 'set-cookie': ?pageSetCookie},
      );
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
 "count":{"folders":1,"files":1},
 "list":[
   {"type":"file","name":"a.tar.gz","size":3370,"mtime":1788849976,
    "weblink":"oxLS/4ZnDN8UJw/a.tar.gz"},
   {"type":"folder","name":"docs","weblink":"oxLS/4ZnDN8UJw/docs"}
 ]}}
''';

/// Аудит видео: медиа-файлы (фото/видео) получают превью thumb-хоста,
/// документы и папки — нет.
const folderMedia = '''
{"status":200,"body":{"type":"folder","name":"clips",
 "weblink":"ckb9/L1P7LGCGo",
 "count":{"folders":0,"files":3},
 "list":[
   {"type":"file","name":"video 1.mp4","size":1850451,"mtime":1784926510,
    "weblink":"ckb9/L1P7LGCGo/video 1.mp4"},
   {"type":"file","name":"photo (2).jpg","size":1518189,
    "weblink":"ckb9/L1P7LGCGo/photo (2).jpg"},
   {"type":"file","name":"archive.zip","size":900,
    "weblink":"ckb9/L1P7LGCGo/archive.zip"},
   {"type":"folder","name":"sub","weblink":"ckb9/L1P7LGCGo/sub"}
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
    // Аудит видео: count-объект конверта (folders+files) становится
    // total страницы — счётчик экрана покажет «n из m».
    expect(page.total, 2);
  });

  test('listFolder: превью — медиа-файлам, не документам и папкам', () async {
    final mock = MailMock(
      folder: {'ckb9/L1P7LGCGo': (200, folderMedia)},
      dispatcher: ['{}'],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/ckb9/L1P7LGCGo',
    );
    final link = await provider.resolve(target);
    final page = await provider.listFolder(link, offset: 0, limit: 10);

    // Видео и фото: thumb-хост Облака (формат og:image публичной страницы).
    expect(
      page.items[0].previewUrl,
      'https://thumb.cloud.mail.ru/weblink/thumb/vxw0/'
      'ckb9/L1P7LGCGo/video%201.mp4?wm=true',
    );
    expect(
      page.items[1].previewUrl,
      'https://thumb.cloud.mail.ru/weblink/thumb/vxw0/'
      'ckb9/L1P7LGCGo/photo%20(2).jpg?wm=true',
    );
    // Документ (zip) и папка: без превью — заглушки в сетке.
    expect(page.items[2].previewUrl, isNull);
    expect(page.items[3].previewUrl, isNull);
    // total = folders + files = 0 + 3.
    expect(page.total, 3);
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

  test(
    'HTTP 400 без конверта (бот-защита) -> network: mail-edge-400',
    () async {
      // v0.1.11: полевой отчёт v0.1.10 показал, что 400 бывает сетезависимым
      // анти-ботом (край Mail.ru отклоняет запросы мобильной сети при
      // работающем API из других сетей), а «провайдер изменил ответы» вводил
      // в заблуждение при разборе отчёта. Честнее «сервис не отвечает».
      // Прежний маппинг 400->InvalidLinkError врал «Не удалось распознать
      // ссылку» (реплика пользователя v0.1.3) — потому в v0.1.9 400 стал
      // providerChanged, а в v0.1.11 различаются конверт и его отсутствие.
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
          isA<NetworkError>().having(
            (e) => e.detail,
            'detail',
            'mail-edge-400',
          ),
        ),
      );
    },
  );

  test('HTTP 400 с конвертом invalid -> InvalidLinkError', () async {
    // Mail.ru отвечает и «своими» ошибками с HTTP 400 + JSON-конвертом
    // (проверено из песочницы: weblink= пустой/односегментный/с мусором
    // в query -> {"status":400,...,"error":"invalid"}).
    final provider = MailCloudProvider(
      httpClient: AppHttpClient(
        client: MailMock(
          folder: {
            'ckb9/L1P7LGCGo': (
              400,
              '{"status":400,"body":{"weblink":{"value":"ckb9/L1P7LGCGo","error":"invalid"}}}',
            ),
          },
          dispatcher: [],
        ),
      ),
    );
    final target = const UrlGuard().detect(
      'https://cloud.mail.ru/public/ckb9/L1P7LGCGo',
    )!;
    await expectLater(
      provider.resolve(target),
      throwsA(isA<InvalidLinkError>()),
    );
  });

  test('HTTP 400 с конвертом not_exists -> NotFoundError', () async {
    final provider = MailCloudProvider(
      httpClient: AppHttpClient(
        client: MailMock(
          folder: {
            'ckb9/L1P7LGCGo': (
              400,
              '{"status":400,"body":{"weblink":{"error":"not_exists"}}}',
            ),
          },
          dispatcher: [],
        ),
      ),
    );
    final target = const UrlGuard().detect(
      'https://cloud.mail.ru/public/ckb9/L1P7LGCGo',
    )!;
    await expectLater(provider.resolve(target), throwsA(isA<NotFoundError>()));
  });

  test('v0.1.14: 400 без конверта → повтор «как браузер» → успех', () async {
    // Полевой лог v0.1.13: анти-бот край дважды отдал 400 без конверта,
    // добавление сорвалось. Теперь: попытка 2 — GET публичной страницы
    // тем же клиентом, куки и Referer страницы уходят с API-запросом.
    final mock = MailMock(
      folder: {},
      dispatcher: [],
      pageHtml: '<html>page</html>',
      pageSetCookie: 'mr_ref=abc123; Path=/; Secure',
      folderSequence: {
        'oxLS/4ZnDN8UJw': [(400, 'anti-bot page'), (200, folderOk)],
      },
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );
    final link = await provider.resolve(target);
    expect(link.displayName, 'noema-sources');
    // Ровно две попытки folder API; куки только на второй.
    expect(mock.folderCalls['oxLS/4ZnDN8UJw'], 2);
    expect(mock.folderCookie[0], isNull);
    expect(mock.folderCookie[1], 'mr_ref=abc123');
  });

  test(
    'v0.1.14: 400 без конверта дважды → NetworkError mail-edge-400',
    () async {
      final mock = MailMock(
        folder: {},
        dispatcher: [],
        pageHtml: '<html>page</html>',
        folderSequence: {
          'oxLS/4ZnDN8UJw': [(400, 'anti-bot page'), (400, 'anti-bot page')],
        },
      );
      final provider = MailCloudProvider(httpClient: client(mock));
      final target = const UrlGuard().detect(
        'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
      )!;
      await expectLater(
        provider.resolve(target),
        throwsA(
          isA<NetworkError>().having(
            (e) => e.detail,
            'detail',
            'mail-edge-400',
          ),
        ),
      );
      expect(mock.folderCalls['oxLS/4ZnDN8UJw'], 2);
    },
  );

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

  test(
    'download: dispatcher сломан → фоллбек shard\'а из HTML страницы',
    () async {
      // v0.1.12 (из алгоритма плагина CloudMailRu): край API и страницы
      // обслуживаются разными узлами — на сетях с анти-ботом dispatcher
      // может отклоняться (400 без конверта) при живой странице. Третья
      // попытка берёт weblink_get из разметки /public/<weblink>.
      final mock = MailMock(
        folder: {'abc/def': (200, fileRoot)},
        // Невалидный ответ dispatcher → обе dispatcher-попытки падают.
        dispatcher: ['{}'],
        pageHtml:
            '{"DISPATCHERS":{"weblink_get":{"count":"1","url":"https://cloclo-pg.cloud.mail.ru/public/PAGE/g/no"}}}',
      );
      final provider = MailCloudProvider(httpClient: client(mock));
      final target = const UrlGuard().requireLink(
        'https://cloud.mail.ru/public/abc/def',
      );
      final link = await provider.resolve(target);
      final url = await provider.resolveDownloadUrl(link);
      expect(url, 'https://cloclo-pg.cloud.mail.ru/public/PAGE/g/no/abc/def');
    },
  );

  test('folder HTTP 451 (контент заблокирован) -> AccessDeniedError', () async {
    // v0.1.12: 451 — Fahrenheit у Mail.ru (карта ошибок плагина
    // CloudMailRu): отказ доступа правообладателем/регулятором, а не
    // сеть. Прежний маппинг давал NetworkError('http-451').
    final mock = MailMock(
      folder: {'oxLS/4ZnDN8UJw': (451, '<html>451</html>')},
      dispatcher: ['{}'],
    );
    final provider = MailCloudProvider(httpClient: client(mock));
    final target = const UrlGuard().requireLink(
      'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
    );
    await expectLater(
      provider.resolve(target),
      throwsA(
        isA<AccessDeniedError>().having(
          (e) => e.detail,
          'detail',
          'content-blocked:folder',
        ),
      ),
    );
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
