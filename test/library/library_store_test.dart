import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/features/library/domain/link_source.dart';

LinkSource source({
  required String id,
  required String url,
  ProviderId provider = ProviderId.yandexDisk,
}) => LinkSource(
  id: id,
  provider: provider,
  url: url,
  publicId: url,
  title: 'Test source',
  note: 'note',
  favorite: false,
  addedAt: DateTime(2026, 12, 6),
  isRootFile: false,
);

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dazed_lib_test');
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('сохранение и загрузка roundtrip', () async {
    final store = LibraryStore(directory: dir);
    final sources = [
      source(id: 'a', url: 'https://disk.yandex.ru/d/abc'),
      source(
        id: 'b',
        url: 'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
        provider: ProviderId.mailCloud,
      ).copyWith(lastOpenedAt: DateTime(2026, 12, 6, 10)),
    ];
    await store.save(sources);

    final loaded = await LibraryStore(directory: dir).load();
    expect(loaded.length, 2);
    expect(loaded[0].id, 'a');
    expect(loaded[1].provider, ProviderId.mailCloud);
    expect(loaded[1].lastOpenedAt, isNotNull);
  });

  test('отсутствующий файл -> пустая библиотека', () async {
    final store = LibraryStore(directory: dir);
    expect(await store.load(), isEmpty);
  });

  test('повреждённый JSON -> пустая библиотека и backup-копия', () async {
    final store = LibraryStore(directory: dir);
    final file = File('${dir.path}${Platform.pathSeparator}library.json');
    await file.writeAsString('{broken json', flush: true);

    final loaded = await store.load();
    expect(loaded, isEmpty);
    expect(File('${file.path}.corrupt.bak').existsSync(), isTrue);
  });
}
