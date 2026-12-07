import 'dart:convert';
import 'dart:io';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/data/library_store.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_provider.dart';

/// R-24: экспорт/импорт библиотеки — конверт JSON, дедупликация,
/// устойчивость к повреждённым файлам. Store-файл и контроллер в tmp.
void main() {
  late Directory tempDir;
  late ProviderContainer container;
  late LibraryStore store;

  LinkSource source(String publicId, {String title = 'T', DateTime? added}) =>
      LinkSource(
        id: 'id-$publicId',
        provider: ProviderId.yandexDisk,
        url: publicId,
        publicId: publicId,
        title: title,
        note: '',
        favorite: false,
        addedAt: added ?? DateTime(2026, 1, 1),
        isRootFile: false,
      );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dazed_lib_test');
    store = LibraryStore(directory: tempDir);
    container = ProviderContainer(
      overrides: [libraryStoreProvider.overrideWithValue(store)],
    );
  });

  tearDown(() async {
    container.dispose();
    await tempDir.delete(recursive: true);
  });

  LibraryController controller() =>
      container.read(libraryControllerProvider.notifier);

  Future<void> seed(List<LinkSource> sources) async {
    await store.save(sources);
  }

  test(
    'encodeExport/decodeExport: конверт содержит метаданные и источники',
    () {
      final json = LibraryStore.encodeExport([
        source('https://disk.yandex.ru/d/a'),
      ]);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['app'], 'dazed');
      expect(decoded['schema'], 1);
      expect(decoded['sources'], hasLength(1));
      expect(decoded['exportedAt'], isA<String>());

      final back = LibraryStore.decodeExport(json);
      expect(back, hasLength(1));
      expect(back.first.title, 'T');
      expect(back.first.publicId, 'https://disk.yandex.ru/d/a');
    },
  );

  test('decodeExport: плоский список (старый формат) принимается', () {
    final flat = jsonEncode([source('https://disk.yandex.ru/d/b').toJson()]);
    final back = LibraryStore.decodeExport(flat);
    expect(back, hasLength(1));
  });

  test('decodeExport: чужой конверт и мусор — FormatException', () {
    expect(
      () => LibraryStore.decodeExport(
        jsonEncode(<String, dynamic>{
          'app': 'other-app',
          'sources': <Map<String, dynamic>>[],
        }),
      ),
      throwsFormatException,
    );
    expect(() => LibraryStore.decodeExport('[]'), returnsNormally);
    expect(
      () => LibraryStore.decodeExport('<html>oops</html>'),
      throwsFormatException,
    );
    expect(
      () => LibraryStore.decodeExport(jsonEncode({'app': 'dazed'})),
      throwsFormatException,
    );
  });

  test(
    'importJson: добавляет новые, дубликаты по publicId пропускает',
    () async {
      await seed([source('https://disk.yandex.ru/d/a', title: 'Existing')]);
      // Прогрев контроллера.
      await container.read(libraryControllerProvider.future);

      final export = LibraryStore.encodeExport([
        source('https://disk.yandex.ru/d/a', title: 'Duplicate'),
        source('https://disk.yandex.ru/d/b', title: 'Fresh'),
      ]);

      final result = await controller().importJson(export);
      expect(result.added, 1);
      expect(result.duplicates, 1);

      final sources = container.read(libraryControllerProvider).value!.sources;
      expect(sources, hasLength(2));
      // Существующий источник не перезаписан импортом.
      expect(
        sources
            .where((s) => s.publicId == 'https://disk.yandex.ru/d/a')
            .first
            .title,
        'Existing',
      );
      // Сохранено на диск.
      final onDisk = await store.load();
      expect(onDisk, hasLength(2));
    },
  );

  test(
    'importJson: повреждённая запись пропускается, файл в целом валиден',
    () async {
      await container.read(libraryControllerProvider.future);
      final envelope = jsonEncode(<String, dynamic>{
        'app': 'dazed',
        'schema': 1,
        'exportedAt': '2026-01-01T00:00:00.000Z',
        'sources': [
          source('https://disk.yandex.ru/d/c').toJson(),
          <String, dynamic>{
            'id': 'broken',
            'provider': 'yandexDisk',
          }, // нет url/publicId
        ],
      });
      final result = await controller().importJson(envelope);
      expect(result.added, 1);
    },
  );

  test('importJson: не-JSON строка — ImportFailure(bad-format)', () async {
    await container.read(libraryControllerProvider.future);
    final result = await controller().importJson('not json at all');
    expect(result, isA<ImportFailure>());
    expect((result as ImportFailure).code, 'bad-format');
  });

  test('exportJson: контроллер отдаёт конверт текущего состояния', () async {
    await seed([source('https://disk.yandex.ru/d/e')]);
    await container.read(libraryControllerProvider.future);
    final json = controller().exportJson();
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded['app'], 'dazed');
    expect((decoded['sources'] as List), hasLength(1));
  });

  test(
    'фейковый провайдер контракта: страницы без сети (помощник R-25)',
    () async {
      final registry = fakeRegistry();
      final target = registry.detect('https://disk.yandex.ru/d/testpublic');
      expect(target, isNotNull);
      final provider = registry.providerFor(target!);
      final resolved = await provider.resolve(target);
      expect(resolved.displayName, 'Fake Folder');
      final page = await provider.listFolder(resolved);
      expect(page.items, hasLength(2));
      expect(page.hasMore, isFalse);

      final failing = fakeRegistry(failListing: true);
      final p2 = failing.providerFor(target);
      try {
        await p2.listFolder(resolved);
        fail('should throw');
      } on AppError catch (e) {
        expect(e.code, 'network');
      }
    },
  );

  // CloudItem round-trip нужен офлайн-снимку (R-15): кеш сериализует items.
  test('CloudItem.toJson/fromJson: полный круг', () {
    const item = CloudItem(
      name: 'photo.jpg',
      isFolder: false,
      identity: 'photo.jpg',
      size: 2048,
      mimeType: 'image/jpeg',
    );
    final back = CloudItem.fromJson(item.toJson());
    expect(back.name, item.name);
    expect(back.size, item.size);
    expect(back.isFolder, item.isFolder);
  });
}
