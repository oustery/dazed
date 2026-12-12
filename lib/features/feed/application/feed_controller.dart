import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/media/media_type.dart';
import '../../../core/network/cancellation.dart';
import '../../../core/text/search_normalizer.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../../providers/contract/folder_pagination.dart';
import '../../library/application/library_controller.dart';
import '../../library/domain/link_source.dart';

/// Общая лента всех файлов из всех ссылок (фидбек 2026-12-10, п.5).
///
/// Стратегия v1: fair-share обход источников (по одной странице на источник
/// за шаг, лимит API расходуется равномерно), слияние страниц в единый
/// отсортированный список. FolderMerger.comparator задаёт тотальный порядок,
/// поэтому конкатенация с последующей сортировкой эквивалентна merge-k.
/// Лента живёт в памяти сессии (кеш папок остаётся у экрана папки);
/// поиск и фильтры — по загруженной части, что честно показывается в UI
/// (тот же принцип, что и поиск по папке).

/// Элемент ленты: файл или папка конкретного источника.
class FeedItem {
  const FeedItem({required this.source, required this.item});

  final LinkSource source;
  final CloudItem item;

  /// Устойчивая идентичность: один файл в двух ссылках — две записи
  /// (это разные источники), но повтор страницы того же источника
  /// дедуплицируется по этой строке.
  String get identity => '${source.id}|${item.identity}';

  MediaKind get kind => const MediaTypeDetector().detect(
    mimeType: item.mimeType,
    fileName: item.name,
  );
}

/// Фильтры ленты (провайдер/тип/поиск — поверх загруженных элементов).
class FeedFilters {
  const FeedFilters({this.provider, this.kind, this.query = ''});

  final ProviderId? provider;
  final MediaKind? kind;
  final String query;

  /// v0.1.32 (исправление): явные флаги сброса. copyWith не отличает
  /// «не передано» от «передано null», из-за чего чипы «Все» (провайдер
  /// и тип) не сбрасывали фильтр — кнопки были мёртвыми (паттерн
  /// clearDownloadTreeUri из settings_controller).
  FeedFilters copyWith({
    ProviderId? provider,
    MediaKind? kind,
    String? query,
    bool clearProvider = false,
    bool clearKind = false,
  }) => FeedFilters(
    provider: clearProvider ? null : (provider ?? this.provider),
    kind: clearKind ? null : (kind ?? this.kind),
    query: query ?? this.query,
  );

  bool get isEmpty => provider == null && kind == null && query.isEmpty;
}

/// Чистые операции ленты — покрываются юнит-тестами без контейнера.
class FeedMerger {
  const FeedMerger._();

  /// Слияние страниц: конкатенация + дедупликация по identity + сортировка
  /// общим компаратором (по имени, папки впереди).
  static List<FeedItem> merge(
    Map<LinkSource, List<CloudItem>> pages, {
    FolderSort sort = const FolderSort(
      FolderSortField.name,
      FolderSortDirection.ascending,
    ),
  }) {
    final seen = <String>{};
    final items = <FeedItem>[];
    for (final entry in pages.entries) {
      for (final item in entry.value) {
        final feedItem = FeedItem(source: entry.key, item: item);
        if (seen.add(feedItem.identity)) items.add(feedItem);
      }
    }
    final comparator = FolderMerger.comparator(sort);
    items.sort((a, b) => comparator(a.item, b.item));
    return items;
  }

  /// Фильтр: провайдер, медиа-тип, поиск по нормализованному имени (R-21).
  static bool matches(FeedItem item, FeedFilters filters) {
    if (filters.provider != null && item.source.provider != filters.provider) {
      return false;
    }
    if (filters.kind != null && item.kind != filters.kind) return false;
    final query = filters.query.trim();
    if (query.isNotEmpty &&
        !normalizeForSearch(
          item.item.name,
        ).contains(normalizeForSearch(query))) {
      return false;
    }
    return true;
  }
}

/// Состояние ленты.
class FeedState {
  const FeedState({
    required this.items,
    required this.hasMore,
    required this.loadingMore,
    required this.sourceCount,
    this.offlineSnapshot = false,
  });

  final List<FeedItem> items;
  final bool hasMore;

  /// Загружается следующий шаг fair-share (кнопка «Загрузить ещё»).
  final bool loadingMore;

  final int sourceCount;

  /// Часть источников отдала офлайн-снимок — лента неполная, помечается.
  final bool offlineSnapshot;

  FeedState copyWith({
    List<FeedItem>? items,
    bool? hasMore,
    bool? loadingMore,
    int? sourceCount,
    bool? offlineSnapshot,
  }) => FeedState(
    items: items ?? this.items,
    hasMore: hasMore ?? this.hasMore,
    loadingMore: loadingMore ?? this.loadingMore,
    sourceCount: sourceCount ?? this.sourceCount,
    offlineSnapshot: offlineSnapshot ?? this.offlineSnapshot,
  );
}

/// Размер страницы, запрашиваемой у каждого источника за шаг.
const int feedPagePerSource = 30;

final feedControllerProvider = AsyncNotifierProvider<FeedController, FeedState>(
  FeedController.new,
);

class FeedController extends AsyncNotifier<FeedState> {
  CancellationToken? _cancelToken;
  final Map<String, int> _offsets = {};
  final Map<String, bool> _sourceHasMore = {};

  @override
  Future<FeedState> build() async {
    _cancelToken = CancellationToken();
    ref.onDispose(_cancelToken!.cancel);
    // Библиотека читается один раз (как в FolderController): правки заметок
    // и избранного не должны пере-запрашивать все источники ленты.
    // Обновление состава источников — через пересоздание провайдера
    // (invalidate после добавления, см. feed_screen refresh).
    final library = ref.read(libraryControllerProvider).value;
    final sources = library?.sources ?? const <LinkSource>[];
    if (sources.isEmpty) {
      return const FeedState(
        items: [],
        hasMore: false,
        loadingMore: false,
        sourceCount: 0,
      );
    }
    _offsets.clear();
    _sourceHasMore.clear();
    _offlineFlag = false;

    // Первый шаг fair-share: по одной странице от каждого источника.
    final pages = await _collectPages(sources, firstPage: true);
    final items = FeedMerger.merge(pages);
    return FeedState(
      items: items,
      hasMore: _sourceHasMore.values.any((v) => v),
      loadingMore: false,
      sourceCount: sources.length,
      offlineSnapshot: _offlineFlag,
    );
  }

  /// Следующий шаг fair-share: по странице от каждого источника, у которого
  /// ещё есть данные; новые элементы вливаются в общий список.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    state = AsyncData(current.copyWith(loadingMore: true));
    final library = ref.read(libraryControllerProvider).value;
    final sources =
        library?.sources.where((s) => _sourceHasMore[s.id] == true).toList() ??
        const <LinkSource>[];
    if (sources.isEmpty) {
      state = AsyncData(current.copyWith(loadingMore: false, hasMore: false));
      return;
    }
    final pages = await _collectPages(sources, firstPage: false);
    final fresh = FeedMerger.merge(pages);
    final seen = current.items.map((i) => i.identity).toSet();
    final merged =
        [...current.items, ...fresh.where((i) => seen.add(i.identity))]..sort(
          (a, b) => FolderMerger.comparator(
            const FolderSort(
              FolderSortField.name,
              FolderSortDirection.ascending,
            ),
          )(a.item, b.item),
        );
    state = AsyncData(
      current.copyWith(
        items: merged,
        loadingMore: false,
        hasMore: _sourceHasMore.values.any((v) => v),
      ),
    );
  }

  /// Сбор страниц: resolve + listFolder на каждый источник; ошибки одного
  /// источника не роняют ленту (источник просто пропускается на этом шаге).
  Future<Map<LinkSource, List<CloudItem>>> _collectPages(
    List<LinkSource> sources, {
    required bool firstPage,
  }) async {
    final registry = ref.read(providerRegistryProvider);
    final pages = <LinkSource, List<CloudItem>>{};
    var offline = false;
    await Future.wait(
      sources.map((source) async {
        try {
          final target = registry.guard.detect(source.url);
          if (target == null) return;
          final provider = registry.providerFor(target);
          final offset = firstPage ? 0 : (_offsets[source.id] ?? 0);
          final page = await provider.listFolder(
            ResolvedLink(
              providerId: provider.id,
              displayName: source.title,
              target: target,
              isRootFile: source.isRootFile,
            ),
            offset: offset,
            limit: feedPagePerSource,
            cancelToken: _cancelToken,
          );
          _offsets[source.id] = page.nextOffset;
          _sourceHasMore[source.id] = page.hasMore;
          if (page.items.isNotEmpty) pages[source] = page.items;
        } on AppError {
          offline = true;
        } catch (_) {
          offline = true;
        }
      }),
    );
    if (firstPage && offline && pages.isEmpty) {
      _offlineFlag = true;
    } else if (firstPage) {
      _offlineFlag = false;
    }
    return pages;
  }

  bool _offlineFlag = false;

  /// Признак «все источники недоступны» для пометки офлайн-снимка.
  bool get wentOffline => _offlineFlag;
}
