import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/core/network/cancellation.dart';
import 'package:dazed/features/downloads/data/download_engine.dart';
import 'package:dazed/features/downloads/domain/download_task.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';

/// Локальный HTTP-сервер с поддержкой Range для проверки движка загрузок
/// (план, раздел 11: Content-Range, докачка, отмена, повтор).
class RangeServer {
  RangeServer(
    this.body, {
    this.ignoreRange = false,
    this.chunkSize = 16 * 1024,
    this.chunkDelayMs = 2,
  });

  final Uint8List body;
  final bool ignoreRange;
  final int chunkSize;
  final int chunkDelayMs;
  HttpServer? _server;

  Future<String> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((request) async {
      final range = ignoreRange ? null : request.headers.value('range');
      if (range != null) {
        final m = RegExp(r'bytes=(\d+)-').firstMatch(range);
        if (m != null) {
          final start = int.parse(m.group(1)!);
          if (start >= body.length) {
            request.response.statusCode = 416;
            await request.response.close();
            return;
          }
          request.response.statusCode = 206;
          request.response.headers.set(
            'content-range',
            'bytes $start-${body.length - 1}/${body.length}',
          );
          request.response.headers.set('etag', '"test-etag"');
          await _writeFrom(request.response, start);
          await request.response.close();
          return;
        }
      }
      request.response.statusCode = 200;
      request.response.headers.set('content-length', '${body.length}');
      request.response.headers.set('etag', '"test-etag"');
      await _writeFrom(request.response, 0);
      await request.response.close();
    });
    return 'http://127.0.0.1:${server.port}/payload.bin';
  }

  Future<void> _writeFrom(HttpResponse response, int start) async {
    // Отдаём тело частями, чтобы пауза/отмена срабатывали между чанками.
    var position = start;
    while (position < body.length) {
      final end = (position + chunkSize).clamp(start, body.length);
      response.add(body.sublist(position, end));
      await response.flush();
      position = end;
      await Future<void>.delayed(Duration(milliseconds: chunkDelayMs));
    }
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}

class _TestProvider implements CloudProvider {
  _TestProvider(this.url);

  final String url;

  @override
  ProviderId get id => ProviderId.yandexDisk;
  @override
  String get displayName => 'test';
  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pagination: false,
    serverSort: false,
    previews: false,
    streaming: false,
    passwordLinks: false,
    folderDownload: false,
    experimental: false,
  );

  @override
  bool canHandle(LinkTarget target) => true;

  @override
  Future<ResolvedLink> resolve(LinkTarget target) async => ResolvedLink(
    providerId: id,
    displayName: 'test',
    target: target,
    isRootFile: true,
  );

  @override
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  }) async => const FolderPage(items: [], hasMore: false, nextOffset: 0);

  @override
  Future<String> resolveDownloadUrl(
    ResolvedLink link, {
    String? identity,
  }) async => url;

  @override
  Map<String, String> downloadHeaders() => const {};

  @override
  Stream<List<int>> transformDownload(
    ResolvedLink link,
    Stream<List<int>> raw, {
    int byteOffset = 0,
    String? identity,
  }) => raw;
}

DownloadTask taskFor(String fileName) => DownloadTask(
  id: 't1',
  sourceId: 's1',
  providerName: 'yandexDisk',
  sourceUrl: 'https://disk.yandex.ru/i/testkey',
  identity: '',
  fileName: fileName,
  status: DownloadStatus.running,
  receivedBytes: 0,
  createdAt: DateTime.now(),
);

Future<Directory> tempRoot() async {
  final dir = await Directory.systemTemp.createTemp('dazed_dl_test');
  return dir;
}

void main() {
  test('полная загрузка одним потоком с проверкой содержимого', () async {
    final body = utf8.encode('A' * 50000);
    final server = RangeServer(body);
    final url = await server.start();

    final root = await tempRoot();
    final engine = DownloadEngine(
      httpClient: AppHttpClient(hostValidator: (_) => true),
    );

    final progress = <int>[];
    final result = await engine.run(
      task: taskFor('payload.bin'),
      link: await _TestProvider(url).resolve(
        const LinkTarget(
          provider: ProviderId.yandexDisk,
          publicId: 'https://disk.yandex.ru/i/testkey',
          normalizedUrl: 'https://disk.yandex.ru/i/testkey',
          kind: LinkKind.file,
        ),
      ),
      provider: _TestProvider(url),
      workRoot: root,
      onProgress: (received, total, speed) => progress.add(received),
      isPauseRequested: () async => false,
      isCancelRequested: () => false,
    );

    expect(result.sizeBytes, body.length);
    final finalFile = File('${root.path}${Platform.pathSeparator}payload.bin');
    expect(await finalFile.exists(), isTrue);
    expect(await finalFile.readAsBytes(), body);
    expect(progress.isNotEmpty, isTrue);
    // Журнал удалён: частичный файл больше не нужен
    expect(
      Directory('${root.path}${Platform.pathSeparator}t_t1').existsSync(),
      isFalse,
    );

    await server.close();
    await root.delete(recursive: true);
  });

  test('пауза сохраняет журнал, возобновление докачивает до конца', () async {
    final body = utf8.encode(List.generate(3000, (i) => 'x$i').join(','));
    final server = RangeServer(body, chunkSize: 128, chunkDelayMs: 4);
    final url = await server.start();

    final root = await tempRoot();
    final engine = DownloadEngine(
      httpClient: AppHttpClient(hostValidator: (_) => true),
    );

    var paused = false;
    var pauseRequested = false;

    await expectLater(
      engine.run(
        task: taskFor('data.txt'),
        link: await _TestProvider(url).resolve(
          const LinkTarget(
            provider: ProviderId.yandexDisk,
            publicId: 'x',
            normalizedUrl: 'x',
            kind: LinkKind.file,
          ),
        ),
        provider: _TestProvider(url),
        workRoot: root,
        onProgress: (received, total, speed) {
          if (received > 200 && !paused) {
            paused = true;
            pauseRequested = true;
          }
        },
        isPauseRequested: () async => pauseRequested,
        isCancelRequested: () => false,
      ),
      throwsA(isA<PausedSignal>()),
    );

    // Журнал и part-файл существуют
    final taskDir = Directory('${root.path}${Platform.pathSeparator}t_t1');
    expect(taskDir.existsSync(), isTrue);
    final partFile = File(
      '${taskDir.path}${Platform.pathSeparator}data.txt.part',
    );
    expect(partFile.existsSync(), isTrue);
    final journal = File(
      '${taskDir.path}${Platform.pathSeparator}journal.json',
    );
    expect(journal.existsSync(), isTrue);
    final receivedBefore = partFile.lengthSync();

    // Возобновление: пауза снята, движок продолжает с журнала
    pauseRequested = false;
    final result = await engine.run(
      task: taskFor('data.txt'),
      link: await _TestProvider(url).resolve(
        const LinkTarget(
          provider: ProviderId.yandexDisk,
          publicId: 'x',
          normalizedUrl: 'x',
          kind: LinkKind.file,
        ),
      ),
      provider: _TestProvider(url),
      workRoot: root,
      onProgress: (_, _, _) {},
      isPauseRequested: () async => false,
      isCancelRequested: () => false,
    );

    expect(result.sizeBytes, body.length);
    final finalFile = File('${root.path}${Platform.pathSeparator}data.txt');
    expect(await finalFile.readAsBytes(), body);
    expect(receivedBefore, greaterThan(0));
    expect(receivedBefore, lessThan(body.length));

    await server.close();
    await root.delete(recursive: true);
  });

  test('отмена удаляет временные данные', () async {
    final body = utf8.encode('Z' * 10000);
    final server = RangeServer(body, chunkSize: 64);
    final url = await server.start();

    final root = await tempRoot();
    final engine = DownloadEngine(
      httpClient: AppHttpClient(hostValidator: (_) => true),
    );

    await expectLater(
      engine.run(
        task: taskFor('c.bin'),
        link: await _TestProvider(url).resolve(
          const LinkTarget(
            provider: ProviderId.yandexDisk,
            publicId: 'x',
            normalizedUrl: 'x',
            kind: LinkKind.file,
          ),
        ),
        provider: _TestProvider(url),
        workRoot: root,
        onProgress: (_, _, _) {},
        isPauseRequested: () async => false,
        isCancelRequested: () => true,
      ),
      throwsA(isA<CancelledError>()),
    );

    expect(
      Directory('${root.path}${Platform.pathSeparator}t_t1').existsSync(),
      isFalse,
    );

    await server.close();
    await root.delete(recursive: true);
  });

  test('сервер игнорирует Range (200) — загрузка начинается заново', () async {
    final body = utf8.encode('B' * 30000);
    final server = RangeServer(body, ignoreRange: true, chunkSize: 4096);
    final url = await server.start();

    final root = await tempRoot();
    final taskDir = Directory('${root.path}${Platform.pathSeparator}t_t1');
    await taskDir.create(recursive: true);

    // Подкладываем «частичный» файл и журнал: имитируем прошлую сессию.
    final partFile = File('${taskDir.path}${Platform.pathSeparator}p.bin.part');
    await partFile.writeAsBytes(body.sublist(0, 1000), flush: true);
    final journal = File(
      '${taskDir.path}${Platform.pathSeparator}journal.json',
    );
    await journal.writeAsString(
      jsonEncode({
        'received': 1000,
        'totalSize': body.length,
        'etag': '"test-etag"',
        'fileName': 'p.bin',
      }),
      flush: true,
    );

    final engine = DownloadEngine(
      httpClient: AppHttpClient(hostValidator: (_) => true),
    );
    final result = await engine.run(
      task: taskFor('p.bin'),
      link: await _TestProvider(url).resolve(
        const LinkTarget(
          provider: ProviderId.yandexDisk,
          publicId: 'x',
          normalizedUrl: 'x',
          kind: LinkKind.file,
        ),
      ),
      provider: _TestProvider(url),
      workRoot: root,
      onProgress: (_, _, _) {},
      isPauseRequested: () async => false,
      isCancelRequested: () => false,
    );

    expect(result.sizeBytes, body.length);
    final finalFile = File('${root.path}${Platform.pathSeparator}p.bin');
    expect(await finalFile.readAsBytes(), body);

    await server.close();
    await root.delete(recursive: true);
  });
}
