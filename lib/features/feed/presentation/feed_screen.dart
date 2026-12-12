// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
import 'dart:async';
import 'dart:convert';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media/media_type.dart';
import '../../../core/util/file_size.dart';
import '../../../design_system/tokens.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../downloads/application/enqueue_files.dart';
import '../../library/application/library_controller.dart';
import '../../settings/application/settings_controller.dart';
import '../application/feed_controller.dart';

/// Экран «Общая лента» (фидбек 2026-12-10, п.5): все файлы всех ссылок
/// одним списком. Фильтры: провайдер, медиа-тип, поиск по загруженной
/// части (честно подписано). Пагинация — шаг fair-share «Загрузить ещё».
class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  FeedFilters _filters = const FeedFilters();
  final _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final feed = ref.watch(feedControllerProvider);
    // v0.1.32 (исправление): лента строилась один раз за сессию —
    // build() контроллера читает библиотеку без watched-зависимостей.
    // (а) Холодный старт до загрузки libraryProvider кэшировал ПУСТУЮ
    // ленту навсегда («Добавьте ссылки» при существующих ссылках);
    // (б) новые источники никогда не появлялись в ленте. Инвалидация —
    // при изменении ЧИСЛА источников (избранное/заметки ленту не трогают).
    ref.listen<AsyncValue<LibraryState>>(libraryControllerProvider, (
      prev,
      next,
    ) {
      final p = prev?.valueOrNull?.sources.length;
      final n = next.valueOrNull?.sources.length;
      if (p != n) {
        ref.invalidate(feedControllerProvider);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s.feedTitle),
            Text(
              s.feedSources.replaceAll(
                '{n}',
                '${feed.value?.sourceCount ?? 0}',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Ds.s16, Ds.s8, Ds.s16, 0),
            child: TextField(
              controller: _queryController,
              decoration: InputDecoration(
                hintText: s.feedSearch,
                prefixIcon: const Icon(Icons.search_outlined),
                suffixIcon: _filters.query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: s.clearSearchTooltip,
                        icon: const Icon(Icons.close_outlined),
                        onPressed: () {
                          _queryController.clear();
                          setState(
                            () => _filters = _filters.copyWith(query: ''),
                          );
                        },
                      ),
              ),
              onChanged: (v) =>
                  setState(() => _filters = _filters.copyWith(query: v)),
            ),
          ),
          _FilterChips(
            filters: _filters,
            onChanged: (f) => setState(() => _filters = f),
          ),
          Expanded(
            child: feed.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(s.errorTitle)),
              data: (state) {
                final visible = state.items
                    .where((i) => FeedMerger.matches(i, _filters))
                    .toList();
                if (visible.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Ds.s16),
                      child: Text(
                        state.items.isEmpty ? s.feedEmpty : s.feedEmptyFiltered,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) =>
                      _FeedTile(item: visible[index]),
                );
              },
            ),
          ),
          // Шаг fair-share: страница от каждого источника, у которого есть
          // ещё данные; кнопка видна, пока хотя бы один источник не исчерпан.
          if (feed.value?.hasMore == true)
            Padding(
              padding: const EdgeInsets.all(Ds.s12),
              child: FilledButton.tonal(
                onPressed: feed.value?.loadingMore == true
                    ? null
                    : () =>
                          ref.read(feedControllerProvider.notifier).loadMore(),
                child: feed.value?.loadingMore == true
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(s.loadMore),
              ),
            ),
        ],
      ),
    );
  }
}

/// Чипы фильтров: провайдер и медиа-тип (пункт 5: «лента всего» с фильтрами).
class _FilterChips extends ConsumerWidget {
  const _FilterChips({required this.filters, required this.onChanged});

  final FeedFilters filters;
  final ValueChanged<FeedFilters> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    Widget chip<T>({
      required String label,
      required T? value,
      required T? selected,
      required ValueChanged<T?> onTap,
    }) => Padding(
      padding: const EdgeInsets.only(right: Ds.s8),
      child: FilterChip(
        label: Text(label),
        selected: selected == value,
        onSelected: (_) => onTap(selected == value ? null : value),
      ),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(Ds.s16, Ds.s8, Ds.s16, Ds.s4),
      child: Row(
        children: [
          chip<String>(
            label: s.filterAll,
            value: 'all',
            selected: filters.provider == null ? 'all' : null,
            // v0.1.32 (исправление): copyWith() без аргументов возвращал
            // те же фильтры — чип «Все» не сбрасывал провайдера.
            onTap: (_) => onChanged(filters.copyWith(clearProvider: true)),
          ),
          chip<ProviderId>(
            label: s.providerYandex,
            value: ProviderId.yandexDisk,
            selected: filters.provider,
            onTap: (v) => onChanged(filters.copyWith(provider: v)),
          ),
          chip<ProviderId>(
            label: s.providerMail,
            value: ProviderId.mailCloud,
            selected: filters.provider,
            onTap: (v) => onChanged(filters.copyWith(provider: v)),
          ),
          chip<ProviderId>(
            label: s.providerMega,
            value: ProviderId.mega,
            selected: filters.provider,
            onTap: (v) => onChanged(filters.copyWith(provider: v)),
          ),
          const VerticalDivider(width: Ds.s16),
          chip<MediaKind>(
            label: s.filterAll,
            value: MediaKind.other,
            selected: filters.kind == null ? MediaKind.other : null,
            // v0.1.32 (исправление): copyWith(kind: null) сохранял прежний
            // kind (null ?? this.kind) — чип «Все» не сбрасывал тип.
            onTap: (_) => onChanged(filters.copyWith(clearKind: true)),
          ),
          chip<MediaKind>(
            label: s.kindVideo,
            value: MediaKind.video,
            selected: filters.kind,
            onTap: (v) => onChanged(filters.copyWith(kind: v)),
          ),
          chip<MediaKind>(
            label: s.kindPhoto,
            value: MediaKind.image,
            selected: filters.kind,
            onTap: (v) => onChanged(filters.copyWith(kind: v)),
          ),
          chip<MediaKind>(
            label: s.kindAudio,
            value: MediaKind.audio,
            selected: filters.kind,
            onTap: (v) => onChanged(filters.copyWith(kind: v)),
          ),
          chip<MediaKind>(
            label: s.kindOther,
            value: MediaKind.other,
            selected: filters.kind,
            onTap: (v) => onChanged(filters.copyWith(kind: v)),
          ),
        ],
      ),
    );
  }
}

/// Карточка ленты: иконка типа, имя, провайдер + размер, действия.
class _FeedTile extends ConsumerWidget {
  const _FeedTile({required this.item});

  final FeedItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final cloudItem = item.item;
    final providerLabel = switch (item.source.provider) {
      ProviderId.yandexDisk => s.providerYandex,
      ProviderId.mailCloud => s.providerMail,
      ProviderId.mega => s.providerMega,
    };
    final sizeText = cloudItem.isFolder
        ? providerLabel
        : '$providerLabel · ${FileSizeFormat().format(cloudItem.size ?? 0)}';
    final icon = switch (item.kind) {
      MediaKind.video => Icons.movie_outlined,
      MediaKind.image => Icons.image_outlined,
      MediaKind.audio => Icons.music_note_outlined,
      MediaKind.other =>
        cloudItem.isFolder ? Icons.folder_outlined : Icons.description_outlined,
    };

    return ListTile(
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
        child: Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
      ),
      title: Text(cloudItem.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        sizeText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: () => _open(context, ref),
      // Скачивание — только файлы; папки открываются целиком на своём экране.
      trailing: cloudItem.isFolder || !cloudItem.canDownload
          ? null
          : IconButton(
              tooltip: s.downloadTooltip,
              icon: const Icon(Icons.download_outlined),
              onPressed: () =>
                  enqueueFiles(context, ref, item.source.id, [cloudItem]),
            ),
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    final cloudItem = item.item;
    if (cloudItem.isFolder) {
      context.push('/folder/${item.source.id}');
      return;
    }
    // Файлы: фото и видео — сразу в просмотр, остальное — скачивание.
    final encoded = Uri.encodeComponent(jsonEncode(cloudItem.toJson()));
    switch (item.kind) {
      case MediaKind.image:
        context.push('/folder/${item.source.id}/photo?item=$encoded');
      case MediaKind.video:
        context.push('/folder/${item.source.id}/video?item=$encoded');
      case MediaKind.audio || MediaKind.other:
        unawaited(enqueueFiles(context, ref, item.source.id, [cloudItem]));
    }
  }
}
