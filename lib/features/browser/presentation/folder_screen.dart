import 'dart:convert';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/media/media_type.dart';
import '../../../core/network/network_status.dart';
import '../../../core/text/search_normalizer.dart';
import '../../../core/media/preview_cache.dart';
import '../../../core/util/file_size.dart';
import '../../../design_system/components.dart';
import '../../../design_system/dazed_tokens.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/morphing_fab.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../diagnostics/network_diagnostics.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../settings/application/settings_controller.dart';
import '../../library/application/library_controller.dart';
import '../application/folder_controller.dart';
import '../../downloads/domain/download_task.dart';

/// Постановка файлов в очередь (v0.1.16): одиночное скачивание,
/// мультивыбор и «Скачать всё» используют один путь.
Future<void> enqueueFiles(
  BuildContext context,
  WidgetRef ref,
  String sourceId,
  List<CloudItem> items,
) async {
  final library = ref.read(libraryControllerProvider).value;
  final source = library?.sources.where((s) => s.id == sourceId).firstOrNull;
  if (source == null) return;
  final s = ref.read(stringsProvider);
  final queued = await ref
      .read(downloadsControllerProvider.notifier)
      .addDownloadMany(source, items);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(s.selQueued.replaceAll('{n}', '$queued')),
      action: SnackBarAction(
        label: s.snackbarOpen,
        onPressed: () => context.push('/downloads'),
      ),
    ),
  );
}

/// Волна 2 (аудит): сортировка в bottom sheet — поля списком с радио,
/// направление отдельным сегментом. Единственная точка правды состояния —
/// FolderSort в контроллере.
///
/// Волна 3 (аудит 5.10): лист — Frosted Glass с tint 90% (blur дорог на
/// слабых устройствах — правило брифа), появление — пружина снизу 300 мс,
/// высота ≤ 50% экрана, ручка 32×4.
Future<void> showSortSheet(
  BuildContext context,
  WidgetRef ref,
  String sourceId,
  FolderSort current,
  Strings s,
) async {
  final notifier = ref.read(folderControllerProvider(sourceId).notifier);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) =>
        _SortSheet(current: current, notifier: notifier, s: s),
  );
}

class _SortSheet extends ConsumerStatefulWidget {
  const _SortSheet({
    required this.current,
    required this.notifier,
    required this.s,
  });

  final FolderSort current;
  final FolderController notifier;
  final Strings s;

  @override
  ConsumerState<_SortSheet> createState() => _SortSheetState();
}

class _SortSheetState extends ConsumerState<_SortSheet>
    with SingleTickerProviderStateMixin {
  late FolderSort _sort = widget.current;

  // Появление листа — пружина снизу 300 мс (аудит 5.10).
  late final AnimationController _pop = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pop.animateSpring(
        DazedTokens.of(context).spring,
        animationsEnabled: !MediaQuery.disableAnimationsOf(context),
      );
    });
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  void _apply(FolderSort value) {
    setState(() => _sort = value);
    widget.notifier.setSort(value);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            // Раздел 6.9: высота листа ≤ 50% экрана.
            maxHeight: MediaQuery.sizeOf(context).height * 0.5,
          ),
          child: AnimatedBuilder(
            animation: _pop,
            builder: (context, child) {
              final t = _pop.value.clamp(0.0, 1.0);
              return Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * 24),
                  child: child,
                ),
              );
            },
            child: GlassSurface(
              // Фидбек п.8: стекло подчиняется теме (вкл/выкл + sigma/шум).
              enabled: ref.watch(settingsControllerProvider).glassEnabled,
              sigma: ref.watch(settingsControllerProvider).glassSigma,
              noise: ref.watch(settingsControllerProvider).glassNoise,
              tintOpacity: 0.90,
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Ручка 32×4 (раздел 6.9) — прозрачный фон листа
                    // больше не рисует штатную ручку.
                    Center(
                      child: Container(
                        width: 32,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurfaceVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Text(
                        s.sortSheetTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    RadioGroup<FolderSortField>(
                      groupValue: _sort.field,
                      onChanged: (value) {
                        if (value == null) return;
                        _apply(FolderSort(value, _sort.direction));
                      },
                      child: Column(
                        children: [
                          for (final field in FolderSortField.values)
                            RadioListTile<FolderSortField>(
                              value: field,
                              title: Text(sortLabel(field, s)),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: SegmentedButton<FolderSortDirection>(
                        segments: [
                          ButtonSegment(
                            value: FolderSortDirection.ascending,
                            label: Text(s.sortSheetAsc),
                          ),
                          ButtonSegment(
                            value: FolderSortDirection.descending,
                            label: Text(s.sortSheetDesc),
                          ),
                        ],
                        selected: {_sort.direction},
                        onSelectionChanged: (selection) =>
                            _apply(FolderSort(_sort.field, selection.first)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Динамическая Semantics-метка FAB мультивыбора (аудит 6.8: «Скачать
/// выбранные файлы, 2 файла, 2,6 гигабайта»). Размер — сумма известных
/// размеров; если размеры неизвестны — метка без суммы. Чистая функция.
String selectedSemanticsLabel(List<CloudItem> files, Strings s) {
  final size = files.fold<int>(0, (sum, item) => sum + (item.size ?? 0));
  if (size <= 0) {
    return s.selFabSemantic.replaceAll('{n}', '${files.length}');
  }
  final format = FileSizeFormat(
    kb: s.unitKb,
    mb: s.unitMb,
    gb: s.unitGb,
    bytes: s.unitBytes,
    tb: s.unitTb,
  );
  return s.selFabSemanticSize
      .replaceAll('{n}', '${files.length}')
      .replaceAll('{size}', format.format(size));
}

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

  /// Волна 3: FAB мультивыбора в состоянии loading — постановка в очередь.
  bool _enqueuing = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _downloadSelected(List<CloudItem> files) async {
    setState(() => _enqueuing = true);
    await enqueueFiles(context, ref, widget.sourceId, files);
    if (!mounted) return;
    ref
        .read(folderControllerProvider(widget.sourceId).notifier)
        .exitSelection();
    if (mounted) setState(() => _enqueuing = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final folder = ref.watch(folderControllerProvider(widget.sourceId));

    return Scaffold(
      // Волна 3 (аудит 6.8): в мультивыборе FAB «Скачать (N)» — extended
      // со стадионной формой (MD3), loading при постановке в очередь,
      // dynamic Semantics с суммой. FAB уступает место панели действий:
      // скачало приложение-кнопку appbar больше нет — один CTA скачивания.
      floatingActionButton: folder.maybeWhen(
        data: (state) {
          if (!state.selection.isActive) return null;
          final files = state.selection.downloadableFrom(state.items);
          return MorphingFab(
            icon: Icons.download_outlined,
            label: s.selDownload.replaceAll('{n}', '${files.length}'),
            semanticLabel: selectedSemanticsLabel(files, s),
            loading: _enqueuing,
            onPressed: files.isEmpty ? null : () => _downloadSelected(files),
          );
        },
        orElse: () => null,
      ),
      appBar: AppBar(
        // Макет CloudBox: заголовок папки + подпись провайдера снизу.
        title: folder.when(
          loading: () => const SizedBox.shrink(),
          error: (_, _) => Text(s.errorTitle),
          data: (state) => state.selection.isActive
              ? Text(
                  s.selTitle.replaceAll('{n}', '${state.selection.ids.length}'),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      state.breadcrumbs.last.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).appBarTheme.titleTextStyle,
                    ),
                    Text(
                      switch (state.source.provider) {
                        ProviderId.yandexDisk => s.providerYandex,
                        ProviderId.mailCloud => s.providerMail,
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
        ),
        actions: folder.maybeWhen(
          data: (state) {
            final notifier = ref.read(
              folderControllerProvider(widget.sourceId).notifier,
            );
            // Режим мультивыбора (v0.1.16): выбрать все / выход; скачивание
            // — на FAB-пилюле (волна 3), не дублем в appbar.
            if (state.selection.isActive) {
              return [
                IconButton(
                  tooltip: s.selSelectAll,
                  icon: const Icon(Icons.select_all_outlined),
                  onPressed: notifier.selectAllFiles,
                ),
                IconButton(
                  tooltip: s.selExit,
                  icon: const Icon(Icons.close_outlined),
                  onPressed: notifier.exitSelection,
                ),
              ];
            }
            return [
              // «Скачать всё»: файлы загруженной части папки (ключевой
              // сценарий № 5 из аудита).
              IconButton(
                tooltip: s.downloadAllTooltip,
                icon: const Icon(Icons.download_outlined),
                onPressed: () => enqueueFiles(
                  context,
                  ref,
                  widget.sourceId,
                  state.items.where((i) => !i.isFolder).toList(),
                ),
              ),
              // Тумблер вида (макет/скриншот): в режиме сетки иконка
              // «список» внутри тонального круга (surface-container-
              // highest), в списке — контурная иконка «сетка».
              state.isGridView
                  ? IconButton.filledTonal(
                      tooltip: s.listTooltip,
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurface,
                      ),
                      icon: const Icon(Icons.view_list_outlined),
                      onPressed: () => ref
                          .read(
                            folderControllerProvider(widget.sourceId).notifier,
                          )
                          .toggleView(),
                    )
                  : IconButton(
                      tooltip: s.gridTooltip,
                      icon: const Icon(Icons.grid_view_outlined),
                      onPressed: () => ref
                          .read(
                            folderControllerProvider(widget.sourceId).notifier,
                          )
                          .toggleView(),
                    ),
              // Волна 2: сортировка — bottom sheet вместо popup-меню.
              IconButton(
                tooltip: s.sortSheetTitle,
                icon: const Icon(Icons.sort_outlined),
                onPressed: () =>
                    showSortSheet(context, ref, widget.sourceId, state.sort, s),
              ),
            ];
          },
          orElse: () => <Widget>[],
        ),
      ),
      body: folder.when(
        loading: () {
          // Волна 2: скелетон совпадает с сохранённым режимом (список/сетка).
          final grid =
              (ref.read(sharedPreferencesProvider).getString('folder.view') ??
                  'list') ==
              'grid';
          return grid
              ? Semantics(
                  label: s.skeletonGridSemantic,
                  child: const SkeletonGrid(),
                )
              : ListView(
                  children: const [
                    SkeletonTile(),
                    SkeletonTile(),
                    SkeletonTile(),
                    SkeletonTile(),
                    SkeletonTile(),
                    SkeletonTile(),
                  ],
                );
        },
        error: (e, _) => _ErrorView(sourceId: widget.sourceId, error: e),
        data: (state) => _FolderBody(
          state: state,
          sourceId: widget.sourceId,
          searchController: _search,
        ),
      ),
    );
  }
}

String sortLabel(FolderSortField field, Strings s) => switch (field) {
  FolderSortField.name => s.sortName,
  FolderSortField.date => s.sortDate,
  FolderSortField.size => s.sortSize,
  FolderSortField.type => s.sortType,
  FolderSortField.natural => s.sortNatural,
};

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
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final state = widget.state;
    final controller = ref.read(
      folderControllerProvider(widget.sourceId).notifier,
    );
    final net = ref.watch(networkStatusProvider).value ?? NetStatus.online;
    // R-03: на широких окнах (≥840 dp) по умолчанию сетка превью; явный
    // переключатель пользователя работает как прежде (инвертируется).
    final width = MediaQuery.sizeOf(context).width;
    final showGrid = width >= Ds.adaptiveGridMin
        ? !state.isGridView
        : state.isGridView;

    final filtered = state.query.isEmpty
        ? state.items
        : state.items
              .where((item) => matchesSearchQuery(item.name, state.query))
              .toList(growable: false);

    return Column(
      children: [
        // R-15: состояние сети — офлайн объяснён до того, как пользователь
        // спросит «почему ничего не грузится».
        NetBanner(visible: net == NetStatus.offline, text: s.offlineBanner),
        // Хлебные крошки
        SizedBox(
          height: 44,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Builder(
              builder: (context) {
                // Волна 2: длинный путь схлопывается (первый + «…» + два
                // последних); каждый сегмент озвучен для экранных дикторов.
                final crumbs = collapsedCrumbs(state.breadcrumbs);
                return Row(
                  children: [
                    for (var i = 0; i < crumbs.length; i++) ...[
                      if (i > 0)
                        Icon(
                          crumbs[i] == null
                              ? Icons.more_horiz_outlined
                              : Icons.chevron_right_outlined,
                          size: 16,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      if (crumbs[i] != null)
                        Semantics(
                          button: true,
                          label: '${s.open}: ${crumbs[i]!.name}',
                          child: TextButton(
                            onPressed: () => controller.openBreadcrumb(
                              state.breadcrumbs.indexOf(crumbs[i]!),
                            ),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: const Size(0, 32),
                            ),
                            child: Text(
                              crumbs[i]!.name,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: crumbs[i] == state.breadcrumbs.last
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.onSurface
                                        : Theme.of(context).colorScheme.primary,
                                  ),
                              maxLines: 1,
                            ),
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
        // Поиск в загруженной папке — пилюля (спека CloudBox).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: DazedSearchBar(
            hint: s.folderSearchHint,
            controller: widget.searchController,
            onChanged: controller.setQuery,
            suffix: IconButton(
              icon: Icon(
                Icons.info_outline,
                size: 20,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              tooltip: s.folderSearchScope,
              onPressed: () {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(s.folderSearchScope)));
              },
            ),
          ),
        ),
        // Волна 2 (аудит): счётчик загруженной части против полного
        // размера папки — честный ответ «сколько уже доступно»; справа —
        // чип активной сортировки (макет: secondary-container, swap_vert).
        if (state.items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  state.total != null && state.total! > state.items.length
                      ? s.shownOfTotal
                            .replaceAll('{n}', '${state.items.length}')
                            .replaceAll('{m}', '${state.total!}')
                      : s.shownCount.replaceAll('{n}', '${state.items.length}'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(Ds.r8),
                  onTap: () => showSortSheet(
                    context,
                    ref,
                    widget.sourceId,
                    state.sort,
                    s,
                  ),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: Ds.s12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(Ds.r8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.swap_vert_outlined,
                          size: 16,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: Ds.s4),
                        Text(
                          sortLabel(state.sort.field, s),
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSecondaryContainer,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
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
          child: RefreshIndicator(
            // R-16: обновление папки жестом; в офлайне обновление не
            // запускается (остаётся снимок), пользователь получает честное
            // уведомление.
            onRefresh: () async {
              final refreshed = await controller.refresh();
              if (!refreshed) return;
              await ref.read(folderControllerProvider(widget.sourceId).future);
              if (!context.mounted) return;
              HapticFeedback.selectionClick();
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(s.folderRefreshed)));
            },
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
                      icon: state.query.isEmpty
                          ? Icons.folder_open_outlined
                          : Icons.search_off_outlined,
                      title: state.query.isEmpty
                          ? s.folderEmpty
                          : s.folderEmptyFiltered,
                      body: state.query.isEmpty ? '' : s.folderSearchScope,
                    )
                  : (showGrid
                        ? _buildGrid(context, filtered, s)
                        : _buildList(context, filtered, s)),
            ),
          ),
        ),
        // R-15: пометка «показан снимок» — после баннера сети, у контента.
        if (state.offlineSnapshot)
          Padding(
            padding: const EdgeInsets.fromLTRB(Ds.s16, 0, Ds.s16, Ds.s8),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(width: Ds.s8),
                Expanded(
                  child: Text(
                    s.offlineSnapshot,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ),
              ],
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
                : FilledButton.tonalIcon(
                    onPressed: () => controller.loadMore(),
                    icon: const Icon(Icons.expand_more, size: 18),
                    label: Text(s.loadMore),
                  ),
          ),
      ],
    );
  }

  Widget _buildList(BuildContext context, List<CloudItem> items, Strings s) {
    return ListView.builder(
      // Физика «всегда тянущаяся» — pull-to-refresh работает на коротком
      // списке тоже (R-16).
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      itemCount: items.length,
      itemBuilder: (context, index) =>
          _ItemTile(item: items[index], sourceId: widget.sourceId),
    );
  }

  Widget _buildGrid(BuildContext context, List<CloudItem> items, Strings s) {
    // Сетка макета CloudBox: 2 колонки на телефоне (max 200 dp), зазор 12.
    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.05,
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

    // v0.1.16: состояние мультивыбора и бейдж «скачано» — из общего
    // состояния очереди и состояния папки, без отдельных запросов.
    final folderState = ref.watch(folderControllerProvider(sourceId)).value;
    final selecting = folderState?.selection.isActive ?? false;
    final selected =
        folderState?.selection.ids.contains(item.identity) ?? false;
    final downloaded =
        !item.isFolder &&
        (ref
                .watch(downloadsControllerProvider)
                .value
                ?.tasks
                .any(
                  (t) =>
                      t.sourceId == sourceId &&
                      t.identity == item.identity &&
                      t.status == DownloadStatus.completed,
                ) ??
            false);

    void open() {
      // Тап в режиме выбора переключает выделение (M3 pattern).
      if (selecting && !item.isFolder) {
        HapticFeedback.selectionClick();
        ref
            .read(folderControllerProvider(sourceId).notifier)
            .toggleSelect(item);
        return;
      }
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
          enqueueFiles(context, ref, sourceId, [item]);
      }
    }

    Future<void> onLongPress() async {
      // R-06: тактильный отклик. v0.1.16: долгое нажатие — вход в
      // мультивыбор (стандарт M3); скачивание одним файлом остаётся
      // на кнопке в строке, пакетное — в панели выбора.
      HapticFeedback.mediumImpact();
      if (item.isFolder) return;
      ref
          .read(folderControllerProvider(sourceId).notifier)
          .enterSelection(item);
    }

    // R-06: семантическая метка жеста — экранные дикторы объявляют
    // действие долгого нажатия; tap описан базовыми свойствами ListTile.
    final semanticsLabel = item.isFolder
        ? '${s.open}: ${item.name}'
        : '${s.semanticsDownload}: ${item.name}';

    final selectionMark = (selected || downloaded)
        ? Positioned(
            top: 4,
            right: 4,
            child: Icon(
              selected ? Icons.check_circle : Icons.check_circle_outline,
              size: 22,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface,
              semanticLabel: selected ? s.selectedLabel : s.downloadedBadge,
            ),
          )
        : null;

    // Карточка файла по макету CloudBox: контейнер r16 на
    // surface-container, превью r12 на surface-container-highest с
    // чёрным mono-бейджем расширения (MP4/MOV), строка имени и meta
    // с табличными цифрами, скачивание — кнопка 32 dp.
    Widget tileCard({required bool listMode}) {
      final extension = item.isFolder ? null : _extensionOf(item.name);
      final metaRow = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  item.isFolder ? s.folderName : _fileMeta(item, format, s),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: Ds.s4),
          if (selecting && !item.isFolder)
            const SizedBox(width: 32)
          else if (item.isFolder)
            Icon(
              Icons.chevron_right_outlined,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            )
          else if (downloaded)
            Icon(
              Icons.check_circle_outline,
              size: 20,
              color: theme.colorScheme.primary,
              semanticLabel: s.downloadedBadge,
            )
          else
            IconButton(
              tooltip: s.downloadFile,
              icon: Icon(
                Icons.download_outlined,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: () {
                HapticFeedback.selectionClick();
                enqueueFiles(context, ref, sourceId, [item]);
              },
            ),
        ],
      );
      final preview = Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(Ds.r12),
            ),
            alignment: Alignment.center,
            child: item.previewUrl != null && !item.isFolder
                ? PreviewImage(
                    url: item.previewUrl,
                    icon: _iconFor(item, kind),
                    borderRadius: BorderRadius.circular(Ds.r12),
                  )
                : Icon(
                    _iconFor(item, kind),
                    size: listMode ? 48 : 32,
                    color: theme.colorScheme.primary,
                  ),
          ),
          if (extension != null)
            Positioned(
              bottom: 4,
              right: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Ds.s4,
                  vertical: 1,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLowest.withValues(
                    alpha: 0.8,
                  ),
                  borderRadius: BorderRadius.circular(Ds.r8),
                ),
                child: Text(
                  extension,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: Ds.fontMono,
                    letterSpacing: 0,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ?selectionMark,
        ],
      );
      return Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(Ds.r16),
          border: selected
              ? Border.all(color: theme.colorScheme.primary, width: 2)
              : selecting
              ? Border.all(color: theme.colorScheme.outlineVariant, width: 1)
              : null,
        ),
        padding: const EdgeInsets.all(Ds.s8),
        child: listMode
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(aspectRatio: 16 / 9, child: preview),
                  const SizedBox(height: Ds.s8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Ds.s4),
                    child: metaRow,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: preview),
                  const SizedBox(height: Ds.s8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Ds.s4),
                    child: metaRow,
                  ),
                ],
              ),
      );
    }

    return Semantics(
      button: true,
      label: semanticsLabel,
      onLongPressHint: '${s.semanticsDownload}: ${item.name}',
      child: InkWell(
        onTap: open,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(Ds.r16),
        child: tileCard(listMode: !compact),
      ),
    );
  }

  /// Расширение файла для бейджа превью (MP4/MOV/JPG); без расширения
  /// или длиннее 4 знаков — бейджа нет.
  String? _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return null;
    final ext = name.substring(dot + 1).toUpperCase();
    return ext.length <= 4 ? ext : null;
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
}
