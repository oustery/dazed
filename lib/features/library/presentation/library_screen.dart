import 'dart:async';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/network_status.dart';
import '../../../core/text/search_normalizer.dart';
import '../../../core/security/url_guard.dart';
import '../../../design_system/components.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/morphing_fab.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../../diagnostics/network_diagnostics.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../updates/presentation/update_flow.dart';
import '../application/intent_receiver.dart';
import '../application/library_controller.dart';
import '../domain/link_source.dart';
import '../../onboarding/presentation/onboarding_card.dart';
import 'link_field.dart';

/// Экран «Библиотека» (раздел 4 плана): верхняя строка, поиск по
/// сохранённым источникам, карточки ссылок, заметная кнопка добавления.
///
/// Волна 3 (аудит): шапка при скролле — Frosted Glass (CustomScrollView +
/// SliverAppBar: контент проходит под стеклом), FAB — MorphingFab
/// (squircle 20, скрывается в пустом состоянии и в поиске), первый
/// запуск — онбординг-карточка над пустой библиотекой (раздел 5.7).
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String _query = '';
  Timer? _searchDebounce;

  /// Контент прокручен под шапкой — стекло включается (М3 «surface on
  /// scroll»: шапка честно показывает, что под ней есть контент).
  bool _scrolled = false;

  /// Онбординг-карточка закрыта в этой сессии (pref пишется в [_dismissCard]).
  bool _cardDismissed = false;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  /// v0.1.16 (волна 1): поиск с дебаунсом 300 мс — пустые состояния
  /// не мелькают при наборе.
  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  /// Закрытие онбординг-карточки: pref `onboarding.card.done` — карточка
  /// больше не возвращается; также закрывается системным жестом «назад».
  Future<void> _dismissCard() async {
    _cardDismissed = true;
    await ref
        .read(sharedPreferencesProvider)
        .setBool('onboarding.card.done', true);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    // Проверка обновлений на старте с ограничением частоты (раздел 9 плана);
    // сеть и GitHub не блокируют приложение.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) runStartupUpdateCheck(context, ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final library = ref.watch(libraryControllerProvider);
    final net = ref.watch(networkStatusProvider).value ?? NetStatus.online;

    // Ссылка пришла извне (Share/ACTION_VIEW) — открываем экран добавления.
    ref.listen<String?>(incomingLinkProvider, (prev, next) {
      if (next != null && next.isNotEmpty) {
        ref.read(incomingLinkProvider.notifier).consume();
        context.push('/add?url=${Uri.encodeComponent(next)}');
      }
    });

    // R-03: адаптивная раскладка. От 600 dp — двухпанельная (NavigationRail
    // настроен в теме, но прежде не использовался нигде); от 840 dp —
    // сетка карточек источников.
    final width = MediaQuery.sizeOf(context).width;
    final twoPane = width >= Ds.adaptivePaneMin;
    final wide = width >= Ds.adaptiveGridMin;

    final offline = ref.watch(offlineProvider).value ?? false;
    final searchActive = _query.isNotEmpty;
    final hasSources = library.value?.sources.isNotEmpty ?? false;
    // Аудит видео: при фокусе поля ссылки/поиска FAB висел над
    // клавиатурой и перекрывал контекст ввода (M3: FAB уступает поле).
    final focusScope = FocusScope.of(context);
    final linkFieldFocus = focusScope.hasFocus;
    final sourcesEmpty = library.maybeWhen(
      data: (state) => state.sources.isEmpty,
      orElse: () => false,
    );
    final cardVisible =
        sourcesEmpty &&
        !_cardDismissed &&
        !(ref.read(sharedPreferencesProvider).getBool('onboarding.card.done') ??
            false);

    Widget trackScroll(Widget child) =>
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            final scrolled = notification.metrics.pixels > 4;
            if (scrolled != _scrolled && mounted) {
              setState(() => _scrolled = scrolled);
            }
            return false;
          },
          child: child,
        );

    // Шапка-слайвер со стеклом при скролле (аудит 5.10: «шапка при
    // скролле — Frosted Glass»). Стекло — GlassReveal: скрытие целиком,
    // потому что BackdropFilter при Opacity(0) всё равно исполняется.
    SliverAppBar headerSliver() => SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: !twoPane,
      title: twoPane ? null : Text(s.libraryTitle),
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      flexibleSpace: GlassReveal(
        visible: _scrolled,
        alignment: Alignment.topCenter,
        child: const FrostedGlass(radius: 0, child: SizedBox.expand()),
      ),
      actions: [
        IconButton(
          tooltip: s.downloadsTitle,
          icon: const Icon(Icons.download_outlined),
          onPressed: () => context.push('/downloads'),
        ),
        IconButton(
          tooltip: s.settingsTooltip,
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => context.push('/settings'),
        ),
      ],
    );

    // v0.1.16 (волна 1): один CTA на экран — поле приёма ссылки.
    // Волна 3: FAB — MorphingFab, скрывается в пустом состоянии (дубль
    // CTA) и во время поиска (аудит 6.8: hidden).
    final content = PopScope(
      canPop: !cardVisible,
      onPopInvokedWithResult: (didPop, result) {
        // Пропуск карточки — системный жест «назад» (раздел 5.7 аудита).
        if (!didPop && cardVisible) _dismissCard();
      },
      child: Scaffold(
        floatingActionButton: MorphingFab(
          // Аудит видео: FAB скрыт и при вводе — не висит над клавиатурой.
          visible: hasSources && !searchActive && !linkFieldFocus,
          icon: Icons.add_link_outlined,
          label: s.libraryEmptyCta,
          semanticLabel: s.addLinkTooltip,
          onPressed: () => context.push('/add'),
        ),
        body: library.when(
          loading: () => trackScroll(
            CustomScrollView(
              slivers: [
                headerSliver(),
                SliverPadding(
                  padding: const EdgeInsets.only(top: 4),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => const SkeletonTile(),
                      childCount: 6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          error: (e, _) {
            // Текст по фактическому коду ошибки: раньше любая ошибка
            // показывалась как «Недостаточно места» (скриншоты v0.1.1).
            final code = e is AppError ? e.code : 'generic';
            final (errTitle, errBody) = errorMessageByCode(code, s);
            return trackScroll(
              CustomScrollView(
                slivers: [
                  headerSliver(),
                  SliverToBoxAdapter(
                    child: ErrorBanner(
                      title: errTitle,
                      message: errBody,
                      icon: errorIconByCode(code),
                      onRetry: () => ref.invalidate(libraryControllerProvider),
                      retryLabel: s.retry,
                      onDiagnostics: () =>
                          showNetworkDiagnostics(context, ref, lastError: e),
                      diagnosticsLabel: s.diagAction,
                    ),
                  ),
                ],
              ),
            );
          },
          data: (state) {
            final sources = state.sources
                .where(
                  (src) =>
                      _query.isEmpty ||
                      matchesSearchQuery(src.title, _query) ||
                      matchesSearchQuery(src.note, _query),
                )
                .toList(growable: false);

            final prefs = ref.watch(sharedPreferencesProvider);
            final cardDone =
                _cardDismissed ||
                (prefs.getBool('onboarding.card.done') ?? false);

            // v0.1.16 (волна 1): поле приёма ссылки — на главном экране.
            final linkField = SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: LinkField(
                  onSubmit: (url) =>
                      context.push('/add?url=${Uri.encodeComponent(url)}'),
                ),
              ),
            );
            final offlineSliver = SliverToBoxAdapter(
              child: offline
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Row(
                        children: [
                          Icon(
                            Icons.wifi_off_outlined,
                            size: 18,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            s.offlineBanner,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    )
                  : null,
            );

            if (state.sources.isEmpty) {
              // Один главный CTA — поле выше (дубль кнопки убран, аудит).
              // Волна 3: карточка первого запуска над пустой библиотекой.
              return trackScroll(
                CustomScrollView(
                  slivers: [
                    headerSliver(),
                    linkField,
                    offlineSliver,
                    if (!cardDone)
                      SliverToBoxAdapter(
                        child: OnboardingCard(onDismiss: _dismissCard),
                      ),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: EmptyState(
                          icon: Icons.link_outlined,
                          title: s.libraryEmptyTitle,
                          body: s.libraryEmptyBody,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return trackScroll(
              RefreshIndicator(
                // R-16: обновление библиотеки жестом.
                onRefresh: _refresh,
                child: CustomScrollView(
                  // Физика «всегда тянущаяся» — жест работает и на
                  // коротком списке.
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    headerSliver(),
                    linkField,
                    offlineSliver,
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: s.searchSourcesHint,
                            prefixIcon: const Icon(Icons.search_outlined),
                            isDense: true,
                            suffixIcon: _query.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: s.clearSearchTooltip,
                                    icon: const Icon(Icons.close_outlined),
                                    onPressed: () =>
                                        setState(() => _query = ''),
                                  ),
                          ),
                          onChanged: _onSearchChanged,
                        ),
                      ),
                    ),
                    sources.isEmpty
                        ? SliverFillRemaining(
                            hasScrollBody: false,
                            child: EmptyState(
                              icon: Icons.search_off_outlined,
                              title: s.folderEmptyFiltered,
                              body: s.folderSearchScope,
                            ),
                          )
                        : wide
                        ? SliverPadding(
                            // R-03: сетка карточек от 840 dp.
                            padding: const EdgeInsets.only(
                              bottom: 96,
                              top: 4,
                              left: Ds.s8,
                              right: Ds.s8,
                            ),
                            sliver: SliverGrid(
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 520,
                                    mainAxisSpacing: Ds.s8,
                                    crossAxisSpacing: Ds.s8,
                                    childAspectRatio: 2.4,
                                  ),
                              delegate: SliverChildBuilderDelegate(
                                (context, index) => _SourceCard(
                                  source: sources[index],
                                  compact: true,
                                ),
                                childCount: sources.length,
                              ),
                            ),
                          )
                        : SliverPadding(
                            padding: const EdgeInsets.only(bottom: 96, top: 4),
                            sliver: SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) =>
                                    _SourceCard(source: sources[index]),
                                childCount: sources.length,
                              ),
                            ),
                          ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    return Scaffold(
      body: Column(
        children: [
          // R-15: баннер состояния сети — офлайн объяснён, библиотека
          // (локальные данные) продолжает работать.
          NetBanner(visible: net == NetStatus.offline, text: s.offlineBanner),
          Expanded(
            child: twoPane
                ? Row(
                    children: [
                      NavigationRail(
                        // R-03: двухпанельная навигация от 600 dp.
                        selectedIndex: 0,
                        extended: wide,
                        onDestinationSelected: (i) {
                          switch (i) {
                            case 1:
                              context.go('/downloads');
                            case 2:
                              context.go('/settings');
                          }
                        },
                        destinations: [
                          NavigationRailDestination(
                            icon: const Icon(Icons.link_outlined),
                            selectedIcon: const Icon(Icons.link_rounded),
                            label: Text(s.libraryTitle),
                          ),
                          NavigationRailDestination(
                            icon: const Icon(Icons.download_outlined),
                            selectedIcon: const Icon(Icons.download_rounded),
                            label: Text(s.downloadsTitle),
                          ),
                          NavigationRailDestination(
                            icon: const Icon(Icons.settings_outlined),
                            selectedIcon: const Icon(Icons.settings_rounded),
                            label: Text(s.settingsTooltip),
                          ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: content),
                    ],
                  )
                : content,
          ),
        ],
      ),
    );
  }

  /// R-16: перезагрузка библиотеки из хранилища и подтверждение.
  /// Библиотека локальна — обновление работает и без сети.
  Future<void> _refresh() async {
    ref.invalidate(libraryControllerProvider);
    await ref.read(libraryControllerProvider.future);
    if (!mounted) return;
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ref.read(stringsProvider).libraryRefreshed)),
    );
  }
}

class _SourceCard extends ConsumerWidget {
  const _SourceCard({required this.source, this.compact = false});

  final LinkSource source;

  /// R-03: компактный вид для сетки на широких окнах — одна строка
  /// метаданных вместо трёх, иначе фиксированная ячейка переполняется.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);

    final providerName = switch (source.provider) {
      ProviderId.yandexDisk => s.providerYandex,
      ProviderId.mailCloud => s.providerMail,
    };

    final lastOpened = source.lastOpenedAt == null
        ? s.neverOpened
        : '${s.lastOpened}: ${s.fmtDateTime(source.lastOpenedAt!.toLocal())}';

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: source.isRootFile
            ? () => _openRoot(context, ref, s)
            : () {
                ref
                    .read(libraryControllerProvider.notifier)
                    .markOpened(source.id);
                context.push('/folder/${source.id}');
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.secondaryContainer,
              child: Icon(
                source.isRootFile
                    ? Icons.insert_drive_file_outlined
                    : Icons.folder_outlined,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
            title: Text(
              source.title.isEmpty ? s.folderName : source.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: compact
                ? Text(
                    providerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (source.note.isNotEmpty)
                        Text(
                          source.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          TagChip(label: providerName),
                          if (source.provider == ProviderId.mailCloud)
                            TagChip(
                              label: s.tagExperimental,
                              icon: Icons.science_outlined,
                            ),
                          if (source.favorite)
                            TagChip(
                              label: s.favoritesSection,
                              icon: Icons.star_outlined,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        lastOpened,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
            isThreeLine: !compact,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: s.favoritesSection,
                  icon: AnimatedSwitcher(
                    duration: Ds.animFast,
                    transitionBuilder: (child, anim) => ScaleTransition(
                      scale: Tween<double>(begin: 0.6, end: 1.0).animate(
                        CurvedAnimation(parent: anim, curve: Ds.easeOut),
                      ),
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Icon(
                      source.favorite
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      key: ValueKey(source.favorite),
                      color: source.favorite
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(libraryControllerProvider.notifier)
                        .toggleFavorite(source.id);
                  },
                ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'delete') {
                      await _confirmDelete(context, ref, s);
                    } else if (value == 'provider') {
                      await _openAtProvider();
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'provider',
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.open_in_new_outlined),
                        title: Text(s.openProviderPage),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.delete_outline),
                        title: Text(s.delete),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openRoot(BuildContext context, WidgetRef ref, Strings s) {
    // Корневой файл: открываем «папку» с единственным файлом.
    ref.read(libraryControllerProvider.notifier).markOpened(source.id);
    context.push('/folder/${source.id}');
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Strings s,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.deleteSourceTitle),
        content: Text(s.deleteSourceBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(libraryControllerProvider.notifier).remove(source.id);
    }
  }

  Future<void> _openAtProvider() async {
    final uri = Uri.tryParse(source.url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
