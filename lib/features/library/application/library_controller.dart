import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/log/log_service.dart';
import '../../../core/network/app_http.dart' show describeTransportError;
import '../../../providers/registry.dart';
import '../domain/link_source.dart';
import '../data/library_store.dart';

/// Хранилище по умолчанию — каталог поддержки приложения.
final libraryStoreProvider = Provider<LibraryStore>((ref) {
  throw UnimplementedError(
    'libraryStoreProvider инициализируется через bootstrapOverrideProvider',
  );
});

/// Провайдер переопределяется в main() после получения каталога.
final libraryControllerProvider =
    AsyncNotifierProvider<LibraryController, LibraryState>(
      LibraryController.new,
    );

class LibraryState {
  const LibraryState({required this.sources, required this.storeReady});

  final List<LinkSource> sources;
  final bool storeReady;

  static const initial = LibraryState(sources: [], storeReady: false);
}

class LibraryController extends AsyncNotifier<LibraryState> {
  LibraryStore? _store;

  @override
  Future<LibraryState> build() async {
    _store = ref.read(libraryStoreProvider);
    // Защитная копия: хранилище может вернуть фиксированный список.
    final sources = [...await _store!.load()]..sort(_byFavoriteThenAdded);
    return LibraryState(sources: sources, storeReady: true);
  }

  static int _byFavoriteThenAdded(LinkSource a, LinkSource b) {
    if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
    return b.addedAt.compareTo(a.addedAt);
  }

  String newId() {
    final rnd = Random();
    final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final tail = List.generate(
      4,
      (_) => rnd.nextInt(36).toRadixString(36),
    ).join();
    return '$time$tail';
  }

  /// v0.1.32 (исправление): сериализация мутаций. Read-modify-write
  /// каждой мутации содержит await'ы (store.save); bulk-импорт запускает
  /// [bulkConcurrency] параллельных воркеров, каждый звал add() — воркеры
  /// читали один и тот же снимок и записывали поверх: часть источников
  /// исчезала и из состояния, и с диска, хотя считалась «added».
  Future<void> _mutationLock = Future<void>.value();

  Future<void> _enqueueMutation(Future<void> Function() task) {
    final next = _mutationLock.then((_) => task());
    // Ошибка одной мутации не роняет цепочку для остальных.
    _mutationLock = next.catchError((Object _) {});
    return next;
  }

  /// Добавление источника с проверкой ссылки у провайдера.
  /// Возвращает результат: ok / duplicate(existing) / error.
  Future<AddResult> add({
    required String rawUrl,
    String? title,
    String? note,
    bool allowDuplicate = false,
  }) async {
    final target = providerRegistry.detect(rawUrl);
    if (target == null) return const AddInvalid();

    final provider = providerRegistry.providerFor(target);
    AddResult result;
    try {
      // Сетевая проверка — вне блокировки (параллелится).
      final resolved = await provider.resolve(target);
      result = const AddError('store-not-ready');
      await _enqueueMutation(() async {
        final store = _store;
        if (store == null) return; // store-not-ready
        final current = state.value?.sources ?? const <LinkSource>[];
        final existing = current
            .where((s) => s.publicId == target.publicId)
            .toList();
        if (existing.isNotEmpty && !allowDuplicate) {
          result = AddDuplicate(existing.first);
          return;
        }

        final source = LinkSource(
          id: newId(),
          provider: target.provider,
          url: target.normalizedUrl,
          publicId: target.publicId,
          title: (title?.trim().isNotEmpty ?? false)
              ? title!.trim()
              : resolved.displayName,
          note: note?.trim() ?? '',
          favorite: false,
          addedAt: DateTime.now(),
          isRootFile: resolved.isRootFile,
        );

        final updated = [...current, source]..sort(_byFavoriteThenAdded);
        await store.save(updated);
        state = AsyncData(LibraryState(sources: updated, storeReady: true));
        LogService.I.info(
          LogCategory.library,
          'library: добавлен источник «${source.title}»'
          ' (${target.provider.name}, ${target.publicId})',
        );
        result = AddOk(source);
      });
      return result;
    } on AppError catch (e) {
      LogService.I.warn(
        LogCategory.library,
        'library: добавление не удалось — ${e.code} (${target.publicId})',
        e.detail,
      );
      return AddError(e.code, e.detail);
    } on TimeoutException {
      return const AddError('network', 'timeout');
    } on SocketException catch (e) {
      // Классический транспортный сбой — честная сетевая категория.
      return AddError('network', describeTransportError(e));
    } on TypeError catch (e) {
      // Приведение типа не прошло: ответ провайдера не соответствует
      // ожидаемой схеме. Это НЕ «нет сети» — маскировать нельзя (v0.1.9:
      // пользователь видел «Проблема с сетью» при рабочей сети).
      return AddError('providerChanged', 'parsing:${e.runtimeType}');
    } on FormatException catch (e) {
      // Обрезанный/нестандартный ответ — та же категория.
      return AddError('providerChanged', 'parsing:${e.runtimeType}');
    } on PlatformException catch (e) {
      // Платформенный сбой в add() возможен только при записи хранилища.
      return AddError('storage', e.code);
    } catch (e) {
      // Всё прочее — не сетевая ошибка. Категория providerChanged с
      // обезличенным типом исключения видна в диагностике.
      return AddError('providerChanged', 'parsing:${e.runtimeType}');
    }
  }

  Future<void> remove(String id) => _enqueueMutation(() async {
    final store = _store;
    final current = state.value?.sources ?? const <LinkSource>[];
    final updated = current.where((s) => s.id != id).toList();
    if (store != null) await store.save(updated);
    state = AsyncData(LibraryState(sources: updated, storeReady: true));
  });

  Future<void> toggleFavorite(String id) => _enqueueMutation(() async {
    final store = _store;
    final current = state.value?.sources ?? const <LinkSource>[];
    final updated =
        current
            .map((s) => s.id == id ? s.copyWith(favorite: !s.favorite) : s)
            .toList()
          ..sort(_byFavoriteThenAdded);
    if (store != null) await store.save(updated);
    state = AsyncData(LibraryState(sources: updated, storeReady: true));
  });

  Future<void> updateNote(String id, String note) => _enqueueMutation(() async {
    final store = _store;
    final current = state.value?.sources ?? const <LinkSource>[];
    final updated = current
        .map((s) => s.id == id ? s.copyWith(note: note.trim()) : s)
        .toList();
    if (store != null) await store.save(updated);
    state = AsyncData(LibraryState(sources: updated, storeReady: true));
  });

  Future<void> markOpened(String id) => _enqueueMutation(() async {
    final store = _store;
    final current = state.value?.sources ?? const <LinkSource>[];
    final updated = current
        .map((s) => s.id == id ? s.copyWith(lastOpenedAt: DateTime.now()) : s)
        .toList();
    if (store != null) await store.save(updated);
    state = AsyncData(LibraryState(sources: updated, storeReady: true));
  });

  /// R-24: экспорт библиотеки — JSON-конверт с текущими источниками.
  /// Тот же формат, что и на диске, обёрнутый метаданными: файл пригоден
  /// для переноса на другое устройство и для резервной копии.
  String exportJson() {
    final sources = state.value?.sources ?? const <LinkSource>[];
    return LibraryStore.encodeExport(sources);
  }

  /// R-24: импорт библиотеки из строки экспорта (конверт или плоский
  /// список). Дедупликация по publicId: существующие источники не
  /// дублируются. Возвращает добавленное число или ошибку формата.
  Future<ImportResult> importJson(String raw) async {
    final store = _store;
    if (store == null) return const ImportFailure('store-not-ready');

    final List<LinkSource> imported;
    try {
      imported = LibraryStore.decodeExport(raw);
    } on FormatException {
      return const ImportFailure('bad-format');
    } catch (_) {
      return const ImportFailure('bad-format');
    }
    if (imported.isEmpty) return const ImportResult(added: 0, duplicates: 0);

    final current = state.value?.sources ?? const <LinkSource>[];
    final knownIds = current.map((s) => s.publicId).toSet();
    final fresh = <LinkSource>[];
    var duplicates = 0;
    for (final src in imported) {
      // Источник без publicId (повреждённая запись) пропускается —
      // добавить его нельзя, но остальной файл валиден.
      if (src.publicId.isEmpty) continue;
      if (knownIds.contains(src.publicId)) {
        duplicates++;
        continue;
      }
      knownIds.add(src.publicId);
      fresh.add(src);
    }
    if (fresh.isEmpty) return ImportResult(added: 0, duplicates: duplicates);

    final updated = [...current, ...fresh]..sort(_byFavoriteThenAdded);
    await store.save(updated);
    state = AsyncData(LibraryState(sources: updated, storeReady: true));
    return ImportResult(added: fresh.length, duplicates: duplicates);
  }
}

sealed class AddResult {
  const AddResult();
}

class AddOk extends AddResult {
  const AddOk(this.source);
  final LinkSource source;
}

class AddInvalid extends AddResult {
  const AddInvalid();
}

class AddDuplicate extends AddResult {
  const AddDuplicate(this.existing);
  final LinkSource existing;
}

class AddError extends AddResult {
  const AddError(this.code, [this.detail]);
  final String code;

  /// Обезличенная деталь (v0.1.9): видна в «Проверить соединение»,
  /// чтобы отказ можно было разобрать по этапам. Без ссылок и доменов.
  final String? detail;
}

/// R-24: итог импорта библиотеки.
class ImportResult {
  const ImportResult({required this.added, required this.duplicates});

  /// Добавлено новых источников.
  final int added;

  /// Пропущено как дубликаты (уже есть в библиотеке).
  final int duplicates;
}

/// Импорт не выполнен: файл не удалось разобрать или хранилище не готово.
class ImportFailure extends ImportResult {
  const ImportFailure(this.code) : super(added: 0, duplicates: 0);

  /// Машинный код причины ('bad-format', 'store-not-ready').
  final String code;
}

/// Реестр провайдеров как Riverpod-провайдер для экранов.
final providerRegistryProvider = Provider<ProviderRegistry>(
  (ref) => providerRegistry,
);
