import 'package:dazed/app/app.dart';
import 'package:dazed/features/library/application/bulk_import_controller.dart';
import 'package:dazed/features/library/application/library_controller.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:dazed/providers/registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Фидбек 2026-12-10 (п.4): конвейер массового импорта — классификация
/// через LibraryController.add (та же валидация, что при ручном вводе),
/// ограниченно-параллельная проверка, накопление прогресса.
/// Классификация в тесте — в переопределённом add(): реестр не участвует.

class _CountingLibraryController extends LibraryController {
  _CountingLibraryController();

  int addCalls = 0;

  @override
  Future<LibraryState> build() async =>
      const LibraryState(sources: [], storeReady: true);

  @override
  Future<AddResult> add({
    required String rawUrl,
    String? title,
    String? note,
    bool allowDuplicate = false,
  }) async {
    addCalls++;
    final lower = rawUrl.toLowerCase();
    if (lower.contains('fail')) {
      throw Exception('network');
    }
    if (lower.contains('duplicate')) {
      return AddDuplicate(
        LinkSource(
          id: 'existing',
          provider: ProviderId.yandexDisk,
          url: rawUrl,
          publicId: 'id',
          title: 'Существующая',
          note: '',
          favorite: false,
          addedAt: DateTime(2026, 1, 1),
          isRootFile: false,
        ),
      );
    }
    if (lower.contains('yandex') || lower.contains('mail')) {
      return AddOk(
        LinkSource(
          id: 'new-${rawUrl.length}',
          provider: lower.contains('yandex')
              ? ProviderId.yandexDisk
              : ProviderId.mailCloud,
          url: rawUrl,
          publicId: 'id',
          title: 'Новая',
          note: '',
          favorite: false,
          addedAt: DateTime(2026, 1, 1),
          isRootFile: false,
        ),
      );
    }
    return const AddInvalid();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ProviderContainer> makeContainer() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // Реестр в контроллере bulk не используется напрямую: классификация
        // идёт через LibraryController.add, который фейку не нужен.
        providerRegistryProvider.overrideWithValue(
          ProviderRegistry(providers: const []),
        ),
        libraryControllerProvider.overrideWith(_CountingLibraryController.new),
      ],
    );
  }

  test('конвейер: добавление, дубликаты, нераспознанные, сбои', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final controller = container.read(bulkImportControllerProvider.notifier);

    const text = '''
https://disk.yandex.ru/d/new1
https://cloud.mail.ru/public/new2
https://disk.yandex.ru/d/duplicate
https://unknown.example.com/nope
https://disk.yandex.ru/d/fail
''';
    await controller.runFromText(text);
    final state = container.read(bulkImportControllerProvider);
    expect(state.running, isFalse);
    expect(state.total, 5, reason: 'пять уникальных кандидатов');
    expect(state.checked, 5);
    expect(state.added, 2);
    expect(state.duplicates, 1);
    expect(state.unknown, 1);
    expect(state.errors, 1);
  });

  test(
    'дедупликация до проверки: одинаковые URL проверяются один раз',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(bulkImportControllerProvider.notifier);

      await controller.runFromText('''
https://disk.yandex.ru/d/same
https://DISK.YANDEX.RU/d/same
''');
      final state = container.read(bulkImportControllerProvider);
      expect(state.total, 1);
      final library =
          container.read(libraryControllerProvider.notifier)
              as _CountingLibraryController;
      expect(library.addCalls, 1);
    },
  );

  test('сброс очищает состояние перед новым файлом', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final controller = container.read(bulkImportControllerProvider.notifier);
    await controller.runFromText('https://disk.yandex.ru/d/a');
    controller.reset();
    final state = container.read(bulkImportControllerProvider);
    expect(state.running, isFalse);
    expect(state.total, 0);
    expect(state.results, isEmpty);
  });
}
