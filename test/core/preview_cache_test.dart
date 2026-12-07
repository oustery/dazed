import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dazed/core/media/preview_cache.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class PreviewClient extends http.BaseClient {
  PreviewClient(this.body, {this.contentLength});
  final Uint8List body;
  final int? contentLength;
  int calls = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    return http.StreamedResponse(
      Stream.value(body),
      200,
      contentLength: contentLength,
    );
  }
}

void main() {
  late Directory dir;
  setUp(
    () async => dir = await Directory.systemTemp.createTemp('preview-test'),
  );
  tearDown(() async => dir.delete(recursive: true));

  test('creates directory, coalesces downloads and reuses cache', () async {
    final mock = PreviewClient(Uint8List.fromList([1, 2, 3]));
    final cache = PreviewCache(
      dir: Directory('${dir.path}/nested'),
      limitBytes: 1000,
      httpClient: AppHttpClient(client: mock),
    );
    addTearDown(cache.close);
    const url = 'https://cloud.mail.ru/preview/test';
    final files = await Future.wait([cache.fetch(url), cache.fetch(url)]);
    expect(files[0], isNotNull);
    expect(files[0]!.readAsBytesSync(), [1, 2, 3]);
    expect(files[0]!.path, files[1]!.path);
    expect(await cache.fetch(url), isNotNull);
    expect(mock.calls, 1);
  });

  test('rejects unknown hosts and oversized streams', () async {
    final mock = PreviewClient(Uint8List(5 * 1024 * 1024 + 1));
    final cache = PreviewCache(
      dir: dir,
      limitBytes: 10000000,
      httpClient: AppHttpClient(client: mock),
    );
    addTearDown(cache.close);
    expect(await cache.fetch('https://evil.example/preview'), isNull);
    expect(mock.calls, 0);
    expect(await cache.fetch('https://cloud.mail.ru/preview/test'), isNull);
    expect(await cache.currentSize(), 0);
  });
}
