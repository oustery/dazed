import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/media/media_type.dart';
import '../../../core/media/preview_cache.dart';
import '../../../core/util/file_size.dart';
import '../../../design_system/components.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../diagnostics/network_diagnostics.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../settings/application/settings_controller.dart';
import '../../library/application/library_controller.dart';
import '../application/folder_controller.dart';
import '../application/folder_filter.dart';

/// Экран «Папка»: название, breadcrumb, поиск в загруженном, сортировка,
/// список/сетка, тип/размер/дата, пагинация, скелетон, повтор после ошибки.
class FolderScreen extends ConsumerStatefulWidget {
  const FolderScreen({
    super.key,
    required this.sourceId,
    required this.initialPath,
  });

  final String sourceId;
  final String initialPath;

  @override
  ConsumerState<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends ConsumerState<FolderScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final folder = ref.watch(folderControllerProvider(widget.sourceId));

    return Scaffold(
      appBar: AppBar(
        title: folder.when(
          loading: () => const SizedBox.shrink(),
          error: (_, _) => Text(s.errorTitle),
          data: (state) => Text(
            state.breadcrumbs.last.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: folder.maybeWhen(
          data: (state) => [
            IconButton(
              tooltip: state.isGridView ? s.listTooltip : s.gridTooltip,
              icon: Icon(
                state.isGridView
                    ? Icons.view_list_outlined
                    : Icons.grid_view_outlined,
              ),
              onPressed: () => ref
                  .read(folderControllerProvider(widget.sourceId).notifier)
                  .toggleView(),
            ),
            PopupMenuButton<FolderSort>(
              tooltip: s.sortMenu,
              icon: const Icon(Icons.sort_outlined),
              onSelected: (value) {
                ref
                    .read(folderControllerProvider(widget.sourceId).notifier)
                    .setSort(value);
              },
              // Один пункт на поле: галочка у активного поля, значок
              // показывает текущее направление; повторный выбор меняет
              // направление (M3 pattern вместо шести безликих пунктов).
              itemBuilder: (context) => [
                for (final field in FolderSortField.values)
                  PopupMenuItem<FolderSort>(
                    value: state.sort.field == field
                        ? FolderSort(
                            field,
                            state.sort.direction ==
                                    FolderSortDirection.ascending
                                ? FolderSortDirection.descending
                                : FolderSortDirection.ascending,
                          )
                        : FolderSort(field, FolderSortDirection.ascending),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          child: state.sort.field == field
                              ? Icon(
                                  Icons.check_outlined,
                                  size: 18,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_sortLabel(field, s))),
                        if (state.sort.field == field)
                          Icon(
                            state.sort.direction ==
                                    FolderSortDirection.ascending
                                ? Icons.arrow_upward_outlined
                                : Icons.arrow_downward_outlined,
                            size: 18,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          orElse: () => <Widget>[],
        ),
      ),
      body: folder.when(
        loading: () => ListView(
          children: const [
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
          ],
        ),
        error: (e, _) => _ErrorView(sourceId: widget.sourceId, error: e),
        data: (state) => _FolderBody(
          state: state,
          sourceId: widget.sourceId,
          searchController: _search,
        ),
      ),
    );
  }

  String _sortLabel(FolderSortField field, Strings s) => switch (field) {
    FolderSortField.name => s.sortName,
    FolderSortField.date => s.sortDate,
    FolderSortField.size => s.sortSize,
  };
}

class _ErrorView extends ConsumerWidget {
  const _ErrorView({required this.sourceId, required this.error});

  final String sourceId;
  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final appError = error is AppError ? error as AppError : null;
    final (title, body) = _messages(appError, s);
    return ErrorBanner(
      title: title,
      message: body,
      onRetry: () => ref.invalidate(folderControllerProvider(sourceId)),
      retryLabel: s.retry,
      onDiagnostics: () =>
          showNetworkDiagnostics(context, ref, lastError: error),
      diagnosticsLabel: s.diagAction,
      onSecondary: () => context.go(
        '/add?url=${Uri.encodeComponent(_sourceUrlOrEmpty(context, ref))}',
      ),
      secondaryLabel: s.openProviderPage,
    );
  }

  String _sourceUrlOrEmpty(BuildContext context, WidgetRef ref) {
    final state = ref.read(folderControllerProvider(sourceId)).value;
    return state?.source.url ?? '';
  }

  (String, String) _messages(AppError? e, Strings s) => switch (e?.code) {
    'invalidLink' => (s.errInvalidLinkTitle, s.errInvalidLinkBody),
    'notFound' => (s.errNotFoundTitle, s.errNotFoundBody),
    'accessDenied' => (s.errAccessDeniedTitle, s.errAccessDeniedBody),
    'passwordRequired' => (s.errPasswordTitle, s.errPasswordBody),
    'rateLimited' => (s.errRateLimitedTitle, s.errRateLimitedBody),
    'network' => (s.errNetworkTitle, s.errNetworkBody),
    'unsupported' => (s.errUnsupportedTitle, s.errUnsupportedBody),
    'providerChanged' => (s.errProviderChangedTitle, s.errProviderChangedBody),
    _ => (s.errNetworkTitle, s.errNetworkBody),
  };
}

class _FolderBody extends ConsumerStatefulWidget {
  const _FolderBody({
    required this.state,
    required this.sourceId,
    required this.searchController,
  });

  final FolderState state;
  final String sourceId;
  final TextEditingController searchController;

  @override
  ConsumerState<_FolderBody> createState() => _FolderBodyState();
}

class _FolderBodyState extends ConsumerState<_FolderBody> {
  FolderFilter _filter = FolderFilter.all;

  @override
  void didUpdateWidget(covariant _FolderBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.breadcrumbs.last.identity !=
        widget.state.breadcrumbs.last.identity) {
      widget.searchController.clear();
      _filter = FolderFilter.all;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final state = widget.state;
    final controller = ref.read(
      folderControllerProvider(widget.sourceId).notifier,
    );

    final filtered = filterFolderItems(state.items, state.query, _filter);

    return Column(
      children: [
        // Хлебные крошки
        if (state.breadcrumbs.length > 1)
          SizedBox(
            height: 44,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (var i = 0; i < state.breadcrumbs.length; i++) ...[
                    if (i > 0)
                      Icon(
                        Icons.chevron_right_outlined,
                        size: 16,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    TextButton(
                      onPressed: () => controller.openBreadcrumb(i),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(0, 32),
                      ),
                      child: Text(
                        state.breadcrumbs[i].name,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: i == state.breadcrumbs.length - 1
                              ? Theme.of(context).colorScheme.onSurface
                              : Theme.of(context).colorScheme.primary,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        // Поиск в загруженной папке
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: TextField(
            controller: widget.searchController,
            onChanged: controller.setQuery,
            decoration: InputDecoration(
              hintText: s.folderSearchHint,
              prefixIcon: const Icon(Icons.search_outlined),
              suffixIcon: IconButton(
                icon: const Icon(Icons.info_outline),
                tooltip: s.folderSearchScope,
                onPressed: () {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(s.folderSearchScope)));
                },
              ),
            ),
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final filter in FolderFilter.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(_filterLabel(filter, s)),
                    selected: _filter == filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
                ),
            ],
          ),
        ),
        if (state.hasMore && !state.loadingMore)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                s.folderLoadedScope,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        if (state.error != null)
          ErrorBanner(
            // Текст и значок по фактическому коду, не всегда «сеть».
            title: errorMessageByCode(state.error!.code, s).$1,
            message: errorMessageByCode(state.error!.code, s).$2,
            icon: errorIconByCode(state.error!.code),
            onRetry: () => ref
                .read(folderControllerProvider(widget.sourceId).notifier)
                .loadMore(),
            retryLabel: s.retry,
            onDiagnostics: () =>
                showNetworkDiagnostics(context, ref, lastError: state.error),
            diagnosticsLabel: s.diagAction,
          ),
        // Список / сетка
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              // Автозагрузка только при реальном скролле к концу списка:
              // для коротких списков (maxScrollExtent == 0) работает явная
              // кнопка «Загрузить ещё» — не выкачиваем папку целиком.
              if (notification is ScrollUpdateNotification &&
                  notification.metrics.maxScrollExtent > 0 &&
                  notification.metrics.pixels >=
                      notification.metrics.maxScrollExtent - 400) {
                controller.loadMore();
              }
              return false;
            },
            child: state.loadingMore && filtered.isEmpty
                ? ListView(
                    children: const [
                      SkeletonTile(),
                      SkeletonTile(),
                      SkeletonTile(),
                      SkeletonTile(),
                    ],
                  )
                : filtered.isEmpty
                ? EmptyState(
                    icon: state.query.isEmpty && _filter == FolderFilter.all
                        ? Icons.folder_open_outlined
                        : Icons.search_off_outlined,
                    title: state.query.isEmpty && _filter == FolderFilter.all
                        ? s.folderEmpty
                        : s.folderEmptyFiltered,
                    body: state.hasMore ? s.folderSearchScope : '',
                  )
                : (state.isGridView
                      ? _buildGrid(context, filtered, s)
                      : _buildList(context, filtered, s)),
          ),
        ),
        // Пагинация: явная кнопка «Загрузить ещё»
        if (state.hasMore || state.loadingMore)
          Padding(
            padding: const EdgeInsets.all(Ds.s8),
            child: state.loadingMore && filtered.isNotEmpty
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  )
                : OutlinedButton(
                    onPressed: () => controller.loadMore(),
                    child: Text(s.loadMore),
                  ),
          ),
      ],
    );
  }

  String _filterLabel(FolderFilter filter, Strings s) => switch (filter) {
    FolderFilter.all => s.filterAll,
    FolderFilter.folders => s.filterFolders,
    FolderFilter.images => s.filterImages,
    FolderFilter.videos => s.filterVideos,
    FolderFilter.audio => s.filterAudio,
    FolderFilter.other => s.filterOther,
  };

  Widget _buildList(BuildContext context, List<CloudItem> items, Strings s) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: items.length,
      itemBuilder: (context, index) =>
          _ItemTile(item: items[index], sourceId: widget.sourceId),
    );
  }

  Widget _buildGrid(BuildContext context, List<CloudItem> items, Strings s) {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.85,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) => _ItemTile(
        item: items[index],
        sourceId: widget.sourceId,
        compact: true,
      ),
    );
  }
}

class _ItemTile extends ConsumerWidget {
  const _ItemTile({
    required this.item,
    required this.sourceId,
    this.compact = false,
  });

  final CloudItem item;
  final String sourceId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final format = FileSizeFormat(
      kb: s.unitKb,
      mb: s.unitMb,
      gb: s.unitGb,
      bytes: s.unitBytes,
      tb: s.unitTb,
    );
    final kind = const MediaTypeDetector().detect(
      mimeType: item.mimeType,
      fileName: item.name,
    );

    void open() {
      if (item.isFolder) {
        ref
            .read(folderControllerProvider(sourceId).notifier)
            .openSubFolder(item);
        return;
      }
      final encoded = Uri.encodeComponent(jsonEncode(item.toJson()));
      switch (kind) {
        case MediaKind.image:
          context.push('/folder/$sourceId/photo?item=$encoded');
        case MediaKind.video:
          context.push('/folder/$sourceId/video?item=$encoded');
        case MediaKind.audio || MediaKind.other:
          _startDownload(context, ref);
      }
    }

    Future<void> onLongPress() => _startDownload(context, ref);

    if (compact) {
      return Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: open,
          onLongPress: item.isFolder ? null : onLongPress,
          borderRadius: BorderRadius.circular(Ds.r12),
          child: Column(
            children: [
              Expanded(
                child:
                    !item.isFolder &&
                        (kind == MediaKind.image || kind == MediaKind.video)
                    ? _CloudPreview(
                        item: item,
                        sourceId: sourceId,
                        icon: _iconFor(item, kind),
                      )
                    : Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(Ds.r12),
                        ),
                        child: Icon(
                          _iconFor(item, kind),
                          size: 36,
                          color: theme.colorScheme.outline,
                        ),
                      ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: ListTile(
        onTap: open,
        onLongPress: item.isFolder ? null : onLongPress,
        leading:
            !item.isFolder &&
                (kind == MediaKind.image || kind == MediaKind.video)
            ? SizedBox(
                width: 44,
                height: 44,
                child: _CloudPreview(
                  item: item,
                  sourceId: sourceId,
                  icon: _iconFor(item, kind),
                ),
              )
            : CircleAvatar(
                backgroundColor: theme.colorScheme.secondaryContainer,
                child: Icon(
                  _iconFor(item, kind),
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          item.isFolder ? (s.folderName) : _fileMeta(item, format, s),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: item.isFolder
            ? const Icon(Icons.chevron_right_outlined)
            : IconButton(
                tooltip: s.downloadFile,
                icon: const Icon(Icons.download_outlined),
                onPressed: () => _startDownload(context, ref),
              ),
      ),
    );
  }

  String _fileMeta(CloudItem item, FileSizeFormat format, Strings s) {
    final size = item.size != null ? format.format(item.size!) : '';
    final date = item.modified != null
        ? s.fmtDateTime(item.modified!.toLocal())
        : '';
    return [size, date].where((v) => v.isNotEmpty).join(' · ');
  }

  IconData _iconFor(CloudItem item, MediaKind kind) => item.isFolder
      ? Icons.folder_outlined
      : switch (kind) {
          MediaKind.image => Icons.image_outlined,
          MediaKind.video => Icons.videocam_outlined,
          MediaKind.audio => Icons.music_note_outlined,
          MediaKind.other => Icons.insert_drive_file_outlined,
        };

  Future<void> _startDownload(BuildContext context, WidgetRef ref) async {
    final library = ref.read(libraryControllerProvider).value;
    final source = library?.sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) return;
    await ref
        .read(downloadsControllerProvider.notifier)
        .addDownload(source, item);
    if (context.mounted) {
      final s = ref.read(stringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.statusQueued),
          action: SnackBarAction(
            label: s.snackbarOpen,
            onPressed: () => context.push('/downloads'),
          ),
        ),
      );
    }
  }
}

/// Uses provider thumbnails when available. For small photos only, an original
/// download is a bounded fallback when the provider has no thumbnail API.
class _CloudPreview extends ConsumerStatefulWidget {
  const _CloudPreview({
    required this.item,
    required this.sourceId,
    required this.icon,
  });
  final CloudItem item;
  final String sourceId;
  final IconData icon;

  @override
  ConsumerState<_CloudPreview> createState() => _CloudPreviewState();
}

class _CloudPreviewState extends ConsumerState<_CloudPreview> {
  String? _url;
  Map<String, String>? _headers;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _CloudPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.identity != widget.item.identity ||
        oldWidget.sourceId != widget.sourceId ||
        oldWidget.item.previewUrl != widget.item.previewUrl) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final generation = ++_generation;
    _url = widget.item.previewUrl;
    _headers = null;
    if (_url != null) return;
    final item = widget.item;
    if (const MediaTypeDetector().detect(
              mimeType: item.mimeType,
              fileName: item.name,
            ) !=
            MediaKind.image ||
        item.size == null ||
        item.size! > 3 * 1024 * 1024) {
      return;
    }
    final state = ref.read(folderControllerProvider(widget.sourceId)).value;
    if (state == null) return;
    final provider = ref
        .read(providerRegistryProvider)
        .byId(state.resolved.providerId);
    try {
      final url = await provider.resolveDownloadUrl(
        state.resolved,
        identity: item.identity,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _url = url;
        _headers = provider.downloadHeaders();
      });
    } catch (_) {
      // Unavailable thumbnails are represented by an icon.
    }
  }

  @override
  Widget build(BuildContext context) =>
      PreviewImage(url: _url, icon: widget.icon, headers: _headers);
}
