import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/log/log_service.dart';
import '../../../core/network/cancellation.dart';
import '../../../core/network/network_status.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../../providers/registry.dart';
import '../../library/application/library_controller.dart';
import '../../library/domain/link_source.dart';
import '../data/folder_cache.dart';
import '../../../providers/contract/folder_pagination.dart';

/// Волна 2 (аудит): длинный путь схлопывается — первый сегмент, разрыв
/// «…», два последних. Чистая функция, тестируется напрямую.
List<Breadcrumb?> collapsedCrumbs(List<Breadcrumb> crumbs) {
  if (crumbs.length <= 4) return List<Breadcrumb?>.of(crumbs);
  return [
    crumbs.first,
    null, // разрыв — рисуется как «…»
    crumbs[crumbs.length - 2],
    crumbs.last,
  ];
}

/// Сегмент хлебной крошки.
class Breadcrumb {
  const Breadcrumb({required this.name, required this.identity});
  final String name;
  final String? identity; // null — корень публичной ссылки
}

/// Мультивыбор файлов (v0.1.16, волна 1 аудита). Чистая логика без
/// Flutter — тестируется напрямую (test/browser/folder_selection_test.dart).
class FolderSelection {
  const FolderSelection([this.ids = const []]);

  /// Идентичности выбранных файлов; пустой список — режим выключен.
  final List<String> ids;

  bool get isActive => ids.isNotEmpty;

  /// Тап по элементу: добавляет или снимает выбор.
  FolderSelection toggle(String identity) => ids.contains(identity)
      ? FolderSelection(ids.where((i) => i != identity).toList())
      : FolderSelection([...ids, identity]);

  /// «Выбрать все файлы»: папки в выбор не попадают — скачиваются
  /// только файлы (папки открываются тапом).
  FolderSelection selectAllFiles(Iterable<CloudItem> items) => FolderSelection(
    items.where((i) => !i.isFolder).map((i) => i.identity).toList(),
  );

  FolderSelection clear() => const FolderSelection();

  /// Файлы, готовые к постановке в очередь: выбор, пересечённый с
  /// текущим списком (элемент мог пропасть при переходе в другую папку).
  List<CloudItem> downloadableFrom(List<CloudItem> items) => items
      .where((i) => !i.isFolder && ids.contains(i.identity))
      .toList(growable: false);
}

/// Состояние экрана папки одного источника.
class FolderState {
  const FolderState({
    required this.source,
    required this.resolved,
    required this.breadcrumbs,
    required this.items,
    required this.offset,
    required this.hasMore,
    required this.loadingMore,
    required this.isGridView,
    required this.sort,
    required this.query,
    this.total,
    this.error,
    this.isRootFile = false,
    this.offlineSnapshot = false,
    this.selection = const FolderSelection(),
  });

  final LinkSource source;
  final ResolvedLink resolved;
  final List<Breadcrumb> breadcrumbs;
  final List<CloudItem> items;
  final int offset;
  final bool hasMore;
  final bool loadingMore;
  final bool isGridView;
  final FolderSort sort;
  final String query;
  final int? total;
  final AppError? error;
  final bool isRootFile;

  /// R-15: содержимое показано из устаревшего снимка кеша — сеть была
  /// недоступна. Экран показывает поясняющий баннер вместо тихой подмены.
  final bool offlineSnapshot;

  /// Активный мультивыбор файлов (v0.1.16).
  final FolderSelection selection;

  FolderState copyWith({
    List<Breadcrumb>? breadcrumbs,
    List<CloudItem>? items,
    int? offset,
    bool? hasMore,
    bool? loadingMore,
    bool? isGridView,
    FolderSort? sort,
    String? query,
    Object? total = _keep,
    AppError? error,
    bool clearError = false,
    bool? offlineSnapshot,
    FolderSelection? selection,
  }) => FolderState(
    source: source,
    resolved: resolved,
    breadcrumbs: breadcrumbs ?? this.breadcrumbs,
    items: items ?? this.items,
    offset: offset ?? this.offset,
    hasMore: hasMore ?? this.hasMore,
    loadingMore: loadingMore ?? this.loadingMore,
    isGridView: isGridView ?? this.isGridView,
    sort: sort ?? this.sort,
    query: query ?? this.query,
    total: total == _keep ? this.total : total as int?,
    error: clearError ? null : (error ?? this.error),
    isRootFile: isRootFile,
    offlineSnapshot: offlineSnapshot ?? this.offlineSnapshot,
    selection: selection ?? this.selection,
  );

  static const Object _keep = Object();
}

/// Контроллер папки: пагинация, сортировка, поиск по загруженному,
/// хлебные крошки. Поиск — только по загруженной части папки (честно
/// показывается в UI).
class FolderController extends FamilyAsyncNotifier<FolderState, String> {
  late ProviderRegistry _registry;

  /// BUG-006: выбранная сортировка живёт в контроллере — она переживает
  /// пересборку (refresh/SWR/смена сортировки) и не сбрасывается на «имя ↕».
  FolderSort _sort = const FolderSort(
    FolderSortField.name,
    FolderSortDirection.ascending,
  );

  /// R-02: отменяется при dispose контроллера (уход с экрана, переход в
  /// другую папку через invalidate) — пагинация перестаёт тратить лимиты.
  CancellationToken? _cancelToken;

  /// Пользователь нажал «Обновить» — эта сборка кеш не отдаёт.
  bool _bypassCache = false;

  /// Фидбек 2026-12-10 (п.2): сервер умеет сортировать только базовые
  /// поля; type и natural — всегда клиентские: в API передаётся null,
  /// а FolderMerger сортирует накопленные страницы сам.
  bool _serverSorted(CloudProvider provider, FolderSort sort) =>
      provider.capabilities.serverSort &&
      switch (sort.field) {
        FolderSortField.name ||
        FolderSortField.date ||
        FolderSortField.size => true,
        FolderSortField.type || FolderSortField.natural => false,
      };

  @override
  Future<FolderState> build(String sourceId) async {
    _registry = ref.read(providerRegistryProvider);
    final cancelToken = CancellationToken();
    _cancelToken = cancelToken;
    ref.onDispose(cancelToken.cancel);
    _bypassCache = consumeFolderCacheBypass(sourceId);
    // Читаем библиотеку один раз: изменение заметок/избранного не должно
    // пересобирать и пере-запрашивать открытую папку. Экран доступен только
    // после загрузки библиотеки, поэтому к этому моменту источник есть.
    final library = ref.read(libraryControllerProvider).value;
    final sources = library?.sources ?? const <LinkSource>[];
    final matches = sources.where((s) => s.id == sourceId).toList();
    if (matches.isEmpty) {
      throw const NotFoundError('source-missing');
    }
    final source = matches.first;

    final target = _registry.guard.detect(source.url);
    if (target == null) throw const InvalidLinkError('source-url-invalid');
    final provider = _registry.providerFor(target);
    cancelToken.throwIfCancelled();
    final resolved = await provider.resolve(target);
    cancelToken.throwIfCancelled();

    final initial = FolderState(
      source: source,
      resolved: resolved,
      breadcrumbs: [Breadcrumb(name: resolved.displayName, identity: null)],
      items: const [],
      offset: 0,
      hasMore: provider.capabilities.pagination,
      loadingMore: true,
      // Волна 2: режим список/сетка переживает перезапуск (prefs), чтобы
      // skeleton загрузки совпадал с фактическим режимом.
      isGridView:
          (ref.read(sharedPreferencesProvider).getString('folder.view') ??
              'list') ==
          'grid',
      sort: _sort,
      query: '',
      isRootFile: resolved.isRootFile,
    );

    if (resolved.isRootFile) {
      // Корневой файл: показываем единственный элемент.
      final item = CloudItem(
        name: resolved.displayName,
        isFolder: false,
        identity: '',
        canDownload: true,
        previewUrl: null,
      );
      final withFile = initial.copyWith(
        items: [item],
        hasMore: false,
        loadingMore: false,
      );
      return withFile;
    }
    return _loadPage(
      initial,
      provider,
      identity: null,
      offset: 0,
      cancelToken: cancelToken,
    );
  }

  Future<FolderState> _loadPage(
    FolderState base,
    CloudProvider provider, {
    required String? identity,
    required int offset,
    CancellationToken? cancelToken,
  }) async {
    final cache = ref.read(folderCacheProvider);
    final key = cache.keyFor(
      sourceId: base.source.id,
      identity: identity,
      offset: offset,
      sort: base.sort,
    );
    // R-10: свежая страница из кеша заменяет сетевой запрос; первая
    // страница дополнительно запускает фоновое обновление (SWR).
    if (!_bypassCache) {
      final cached = await cache.get(key);
      if (cached != null) {
        final merged = FolderMerger.merge(
          existing: base.items,
          fresh: cached.items,
          sort: base.sort,
          serverSorted: _serverSorted(provider, base.sort),
        );
        final result = base.copyWith(
          items: merged,
          offset: cached.nextOffset,
          hasMore: cached.hasMore,
          loadingMore: false,
          total: cached.total,
          clearError: true,
        );
        if (offset == 0) {
          unawaited(_revalidateInBackground(provider, identity, result));
        }
        return result;
      }
    }
    try {
      final page = await provider.listFolder(
        base.resolved,
        itemIdentity: identity,
        offset: offset,
        limit: 50,
        sort: _serverSorted(provider, base.sort) ? base.sort : null,
        cancelToken: cancelToken,
      );
      final merged = FolderMerger.merge(
        existing: base.items,
        fresh: page.items,
        sort: base.sort,
        serverSorted: _serverSorted(provider, base.sort),
      );
      unawaited(
        cache.put(
          key,
          FolderCacheEntry(
            items: page.items,
            nextOffset: page.nextOffset,
            hasMore: page.hasMore,
            total: page.total,
            cachedAt: DateTime.now(),
          ),
        ),
      );
      return base.copyWith(
        items: merged,
        offset: page.nextOffset,
        hasMore: page.hasMore,
        loadingMore: false,
        total: page.total,
        clearError: true,
      );
    } on AppError catch (e) {
      // Отмена — не ошибка сети: её не надо показывать, экран уже мёртв.
      if (e is CancelledError) rethrow;
      // R-15: сеть недоступна, но снимок страницы сохранён с прошлого
      // визита — показываем его с пометкой офлайна вместо пустого экрана.
      // Пагинация в офлайне не имитируется: дальше первой страницы
      // честная ошибка (загрузить «хвост» без сети невозможно).
      if (base.items.isEmpty && offset == 0) {
        final stale = await cache.getStale(key);
        if (stale != null && stale.items.isNotEmpty) {
          return base.copyWith(
            items: stale.items,
            offset: stale.nextOffset,
            hasMore: false,
            loadingMore: false,
            total: stale.total,
            offlineSnapshot: true,
            clearError: true,
          );
        }
      }
      if (base.items.isEmpty && offset == 0) rethrow;
      return base.copyWith(loadingMore: false, error: e);
    }
  }

  /// Stale-while-revalidate (R-10): после мгновенного показа кеш-страницы
  /// первая страница тихо перезапрашивается. Результат применяется, только
  /// если пользователь остался на той же папке и не ушёл дальше по страницам.
  Future<void> _revalidateInBackground(
    CloudProvider provider,
    String? identity,
    FolderState snapshot,
  ) async {
    final cache = ref.read(folderCacheProvider);
    final key = cache.keyFor(
      sourceId: snapshot.source.id,
      identity: identity,
      offset: 0,
      sort: snapshot.sort,
    );
    try {
      final page = await provider.listFolder(
        snapshot.resolved,
        itemIdentity: identity,
        offset: 0,
        limit: 50,
        sort: _serverSorted(provider, snapshot.sort) ? snapshot.sort : null,
        cancelToken: _cancelToken,
      );
      await cache.put(
        key,
        FolderCacheEntry(
          items: page.items,
          nextOffset: page.nextOffset,
          hasMore: page.hasMore,
          total: page.total,
          cachedAt: DateTime.now(),
        ),
      );
      final current = state.value;
      if (current == null) return;
      final sameFolder = current.breadcrumbs.last.identity == identity;
      final untouched =
          current.offset == snapshot.offset &&
          !current.loadingMore &&
          current.query.isEmpty;
      if (!sameFolder || !untouched) return;
      state = AsyncData(
        current.copyWith(
          items: FolderMerger.merge(
            existing: const [],
            fresh: page.items,
            sort: current.sort,
            serverSorted: _serverSorted(provider, current.sort),
          ),
          offset: page.nextOffset,
          hasMore: page.hasMore,
          total: page.total,
          clearError: true,
        ),
      );
    } on AppError {
      // Сеть недоступна — остаёмся на кеш-страницах (офлайн-просмотр).
    }
  }

  /// Слияние страниц: для серверной сортировки просто добавляем; для
  /// клиентской — пересортировываем накопленное.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    state = AsyncData(current.copyWith(loadingMore: true));
    final provider = _registry.byId(current.resolved.providerId);
    final identity = current.breadcrumbs.last.identity;
    try {
      final loaded = await _loadPage(
        current,
        provider,
        identity: identity,
        offset: current.offset,
        cancelToken: _cancelToken,
      );
      // v0.1.32 (исправление): гонка навигации — страница папки A грузилась
      // 3 с, пользователь ушёл в B, медленный ответ затирал содержимое и
      // крошки. Устаревший ответ отбрасывается.
      if (state.value?.breadcrumbs.last.identity != identity) return;
      state = AsyncData(loaded);
    } on AppError catch (e) {
      // loadMore запускается из скролла fire-and-forget: ошибка (в т.ч.
      // отмена при refresh) не должна уходить в зону необработанной.
      if (state.value?.breadcrumbs.last.identity == identity) {
        state = AsyncData(state.value!.copyWith(loadingMore: false, error: e));
      }
    } on Object {
      if (state.value?.breadcrumbs.last.identity == identity) {
        state = AsyncData(state.value!.copyWith(loadingMore: false));
      }
    }
  }

  /// Явное обновление (меню и R-16 pull-to-refresh). Возвращает true,
  /// если сеть запрошена (в офлайне обновление бессмысленно: после
  /// invalidate пользователь увидел бы ошибку вместо сохранённого снимка).
  Future<bool> refresh() async {
    final current = state.value;
    if (current == null) return false;
    // R-15: офлайн — остаёмся на снимке и честно сообщаем об этом.
    final net = ref.read(networkStatusProvider).value;
    if (net == NetStatus.offline) {
      state = AsyncData(current.copyWith(offlineSnapshot: true));
      return false;
    }
    // Явное обновление: следующая сборка кеш не отдаёт (R-10).
    markFolderCacheBypass(current.source.id);
    ref.invalidateSelf();
    return true;
  }

  Future<void> openSubFolder(CloudItem folder) async {
    final current = state.value;
    if (current == null || !folder.isFolder) return;
    final crumbs = [
      ...current.breadcrumbs,
      Breadcrumb(name: folder.name, identity: folder.identity),
    ];
    await _openFolder(crumbs);
  }

  Future<void> openBreadcrumb(int index) async {
    final current = state.value;
    if (current == null) return;
    if (index == current.breadcrumbs.length - 1) return;
    final crumbs = current.breadcrumbs.sublist(0, index + 1);
    await _openFolder(crumbs);
  }

  /// Переход в папку (подпапка или крошка): мгновенный показ из кеша,
  /// затем фоновое обновление первой страницы (SWR).
  Future<void> _openFolder(List<Breadcrumb> crumbs) async {
    final current = state.value;
    if (current == null) return;
    final provider = _registry.byId(current.resolved.providerId);
    final identity = crumbs.last.identity;
    final next = current.copyWith(
      breadcrumbs: crumbs,
      items: const [],
      offset: 0,
      loadingMore: true,
      query: '',
      clearError: true,
      // v0.1.32 (исправление): выделение не сбрасывалось при переходе в
      // другую папку — appbar показывал «Выбрано N», FAB считал 0.
      selection: const FolderSelection(),
    );
    state = AsyncData(next);
    final cache = ref.read(folderCacheProvider);
    final key = cache.keyFor(
      sourceId: current.source.id,
      identity: identity,
      offset: 0,
      sort: current.sort,
    );
    if (!_bypassCache) {
      final cached = await cache.get(key);
      if (cached != null && _cancelToken?.isCancelled != true) {
        final shown = next.copyWith(
          items: cached.items,
          offset: cached.nextOffset,
          hasMore: cached.hasMore,
          total: cached.total,
          loadingMore: false,
        );
        state = AsyncData(shown);
        unawaited(_revalidateInBackground(provider, identity, shown));
        return;
      }
    }
    try {
      final loaded = await _loadPage(
        next,
        provider,
        identity: identity,
        offset: 0,
        cancelToken: _cancelToken,
      );
      // v0.1.32 (исправление): быстрая навигация — тап в B, затем в C;
      // ответ B приходил последним и «выбрасывал» пользователя обратно
      // в B. Устаревший ответ отбрасывается (identity не совпал).
      if (state.value?.breadcrumbs.last.identity != identity) return;
      state = AsyncData(loaded);
    } on AppError catch (e) {
      if (state.value?.breadcrumbs.last.identity == identity) {
        state = AsyncData(next.copyWith(loadingMore: false, error: e));
      }
      LogService.I.error(
        LogCategory.provider,
        'folder: загрузка страницы не удалась — ${e.code}',
        e.detail,
      );
    }
  }

  Future<void> setSort(FolderSort sort) async {
    final current = state.value;
    if (current == null) return;
    if (current.sort.field == sort.field &&
        current.sort.direction == sort.direction) {
      return;
    }
    // BUG-006: смена сортировки пересобирает страницу. Ключ кеша включает
    // sort: для серверной сортировки (Яндекс) страница запрашивается у
    // провайдера заново, для клиентской (Mail.ru) FolderMerger
    // пересортировывает накопленное. Прежде менялся только флаг в state —
    // порядок на экране не обновлялся до следующей догрузки.
    _sort = sort;
    ref.invalidateSelf();
  }

  void toggleView() {
    final current = state.value;
    if (current == null) return;
    final next = !current.isGridView;
    ref
        .read(sharedPreferencesProvider)
        .setString('folder.view', next ? 'grid' : 'list');
    state = AsyncData(current.copyWith(isGridView: next));
  }

  void setQuery(String query) {
    final current = state.value;
    if (current == null) return;
    // R-21: регистр/ё/диакритика нормализуются при сравнении.
    state = AsyncData(current.copyWith(query: query.trim()));
  }

  // ── Мультивыбор (v0.1.16) ──

  /// Long-press по элементу: вход в режим выбора. Папки в выбор не
  /// входят (открываются тапом), поэтому long-press по папке ничего
  /// не делает.
  void enterSelection(CloudItem item) {
    final current = state.value;
    if (current == null || item.isFolder) return;
    state = AsyncData(
      current.copyWith(selection: FolderSelection([item.identity])),
    );
  }

  void toggleSelect(CloudItem item) {
    final current = state.value;
    if (current == null || !current.selection.isActive || item.isFolder) {
      return;
    }
    state = AsyncData(
      current.copyWith(selection: current.selection.toggle(item.identity)),
    );
  }

  void selectAllFiles() {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        selection: current.selection.selectAllFiles(current.items),
      ),
    );
  }

  void exitSelection() {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(selection: current.selection.clear()));
  }
}

final folderControllerProvider =
    AsyncNotifierProvider.family<FolderController, FolderState, String>(
      FolderController.new,
    );
