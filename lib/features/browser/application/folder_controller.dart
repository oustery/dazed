import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../../providers/registry.dart';
import '../../library/application/library_controller.dart';
import '../../library/domain/link_source.dart';
import 'folder_filter.dart';

/// Сегмент хлебной крошки.
class Breadcrumb {
  const Breadcrumb({required this.name, required this.identity});
  final String name;
  final String? identity; // null — корень публичной ссылки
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
  );

  static const Object _keep = Object();
}

/// Контроллер папки: пагинация, сортировка, поиск по загруженному,
/// хлебные крошки. Поиск — только по загруженной части папки (честно
/// показывается в UI).
class FolderController extends FamilyAsyncNotifier<FolderState, String> {
  late ProviderRegistry _registry;
  int _generation = 0;

  @override
  Future<FolderState> build(String sourceId) async {
    _registry = ref.read(providerRegistryProvider);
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
    final resolved = await provider.resolve(target);

    final initial = FolderState(
      source: source,
      resolved: resolved,
      breadcrumbs: [Breadcrumb(name: resolved.displayName, identity: null)],
      items: const [],
      offset: 0,
      hasMore: provider.capabilities.pagination,
      loadingMore: true,
      isGridView: false,
      sort: const FolderSort(
        FolderSortField.name,
        FolderSortDirection.ascending,
      ),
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
    return _loadPage(initial, provider, identity: null, offset: 0);
  }

  Future<FolderState> _loadPage(
    FolderState base,
    CloudProvider provider, {
    required String? identity,
    required int offset,
  }) async {
    try {
      final page = await provider.listFolder(
        base.resolved,
        itemIdentity: identity,
        offset: offset,
        limit: 50,
        sort: provider.capabilities.serverSort ? base.sort : null,
      );
      final merged = _mergeSorted(
        base.items,
        page.items,
        base.sort,
        serverSorted: provider.capabilities.serverSort,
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
      if (base.items.isEmpty) rethrow;
      return base.copyWith(loadingMore: false, error: e);
    }
  }

  /// Слияние страниц: для серверной сортировки просто добавляем; для
  /// клиентской — пересортировываем накопленное.
  List<CloudItem> _mergeSorted(
    List<CloudItem> existing,
    List<CloudItem> page,
    FolderSort sort, {
    required bool serverSorted,
  }) {
    final all = [...existing, ...page];
    if (serverSorted) return all;
    return sortFolderItems(all, sort);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    final generation = _generation;
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    final provider = _registry.byId(current.resolved.providerId);
    try {
      final loaded = await _loadPage(
        current,
        provider,
        identity: current.breadcrumbs.last.identity,
        offset: current.offset,
      );
      if (generation != _generation || state.value == null) return;
      final latest = state.value!;
      state = AsyncData(
        loaded.copyWith(
          query: latest.query,
          isGridView: latest.isGridView,
          sort: latest.sort,
        ),
      );
    } on AppError catch (e) {
      if (generation == _generation && state.value != null) {
        state = AsyncData(state.value!.copyWith(loadingMore: false, error: e));
      }
    }
  }

  Future<void> refresh() async {
    _generation++;
    ref.invalidateSelf();
  }

  Future<void> openSubFolder(CloudItem folder) async {
    final current = state.value;
    if (current == null || !folder.isFolder) return;
    final provider = _registry.byId(current.resolved.providerId);
    final generation = ++_generation;
    final crumbs = [
      ...current.breadcrumbs,
      Breadcrumb(name: folder.name, identity: folder.identity),
    ];
    final next = current.copyWith(
      breadcrumbs: crumbs,
      items: const [],
      offset: 0,
      hasMore: true,
      total: null,
      loadingMore: true,
      query: '',
      clearError: true,
    );
    state = AsyncData(next);
    try {
      final loaded = await _loadPage(
        next,
        provider,
        identity: folder.identity,
        offset: 0,
      );
      if (generation == _generation && state.value != null) {
        final latest = state.value!;
        state = AsyncData(
          loaded.copyWith(query: latest.query, isGridView: latest.isGridView),
        );
      }
    } on AppError catch (e) {
      if (generation == _generation && state.value != null) {
        state = AsyncData(state.value!.copyWith(loadingMore: false, error: e));
      }
    }
  }

  Future<void> openBreadcrumb(int index) async {
    final current = state.value;
    if (current == null) return;
    if (index == current.breadcrumbs.length - 1) return;
    final provider = _registry.byId(current.resolved.providerId);
    final generation = ++_generation;
    final crumbs = current.breadcrumbs.sublist(0, index + 1);
    final next = current.copyWith(
      breadcrumbs: crumbs,
      items: const [],
      offset: 0,
      hasMore: true,
      total: null,
      loadingMore: true,
      query: '',
      clearError: true,
    );
    state = AsyncData(next);
    final identity = crumbs.last.identity;
    try {
      final loaded = await _loadPage(
        next,
        provider,
        identity: identity,
        offset: 0,
      );
      if (generation == _generation && state.value != null) {
        final latest = state.value!;
        state = AsyncData(
          loaded.copyWith(query: latest.query, isGridView: latest.isGridView),
        );
      }
    } on AppError catch (e) {
      if (generation == _generation && state.value != null) {
        state = AsyncData(state.value!.copyWith(loadingMore: false, error: e));
      }
    }
  }

  Future<void> setSort(FolderSort sort) async {
    final current = state.value;
    if (current == null) return;
    final provider = _registry.byId(current.resolved.providerId);
    if ((!provider.capabilities.serverSort &&
            !(current.loadingMore && current.items.isEmpty)) ||
        current.isRootFile) {
      // Local sorting only covers loaded pages. An in-flight page uses the
      // old sort, so invalidate it and permit a fresh load.
      _generation++;
      state = AsyncData(
        current.copyWith(
          sort: sort,
          items: sortFolderItems(current.items, sort),
          loadingMore: false,
        ),
      );
      return;
    }
    final generation = ++_generation;
    final next = current.copyWith(
      sort: sort,
      items: const [],
      offset: 0,
      total: null,
      hasMore: true,
      loadingMore: true,
      clearError: true,
    );
    state = AsyncData(next);
    try {
      final loaded = await _loadPage(
        next,
        provider,
        identity: next.breadcrumbs.last.identity,
        offset: 0,
      );
      if (generation != _generation || state.value == null) return;
      final latest = state.value!;
      state = AsyncData(
        loaded.copyWith(query: latest.query, isGridView: latest.isGridView),
      );
    } on AppError catch (e) {
      if (generation == _generation && state.value != null) {
        state = AsyncData(state.value!.copyWith(loadingMore: false, error: e));
      }
    }
  }

  void toggleView() {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(isGridView: !current.isGridView));
  }

  void setQuery(String query) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(query: query.toLowerCase().trim()));
  }
}

final folderControllerProvider =
    AsyncNotifierProvider.family<FolderController, FolderState, String>(
      FolderController.new,
    );
