// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media/media_type.dart';
import '../../../core/util/file_size.dart';
import '../../../design_system/components.dart';
import '../../../core/errors/app_error.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../../diagnostics/network_diagnostics.dart';
import '../application/downloads_controller.dart';
import '../domain/download_task.dart';
import '../domain/download_task.dart'
    show DownloadTask, DownloadStatus, etaSeconds;

/// Экран «Загрузки»: активные/завершённые/ошибки, скорость и прогресс,
/// действия очереди, экспорт и доступность файла после экспорта.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

/// Фильтры очереди (M3 FilterChip): группа статусов в каждой ячейке.
enum _TasksFilter { all, active, done, failed }

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  _TasksFilter _filter = _TasksFilter.all;

  bool _matches(_TasksFilter f, DownloadStatus status) => switch (f) {
    _TasksFilter.all => true,
    _TasksFilter.active => switch (status) {
      DownloadStatus.queued ||
      DownloadStatus.waitingWifi ||
      DownloadStatus.running ||
      DownloadStatus.paused => true,
      _ => false,
    },
    _TasksFilter.done => status == DownloadStatus.completed,
    _TasksFilter.failed =>
      status == DownloadStatus.failed || status == DownloadStatus.cancelled,
  };

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsControllerProvider);
    final downloads = ref.watch(downloadsControllerProvider);

    return Scaffold(
      appBar: AppBar(title: Text(s.downloadsTitle)),
      body: downloads.when(
        loading: () => ListView(
          children: const [
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
            SkeletonTile(),
          ],
        ),
        error: (e, _) {
          // Текст и значок по фактическому коду ошибки (не «хранилище»).
          final code = e is AppError ? e.code : 'generic';
          final (errTitle, errBody) = errorMessageByCode(code, s);
          return ErrorBanner(
            title: errTitle,
            message: errBody,
            icon: errorIconByCode(code),
            onRetry: () => ref.invalidate(downloadsControllerProvider),
            retryLabel: s.retry,
            onDiagnostics: () =>
                showNetworkDiagnostics(context, ref, lastError: e),
            diagnosticsLabel: s.diagAction,
          );
        },
        data: (state) {
          if (state.tasks.isEmpty) {
            // Устранение тупика (аудит v0.1.15): пустое состояние с
            // явным следующим шагом и объяснением, где живут файлы.
            return EmptyState(
              icon: Icons.download_outlined,
              title: s.downloadsEmptyTitle,
              body: s.downloadsStorageNote,
              actionLabel: s.backToLibrary,
              onAction: () => context.go('/'),
            );
          }
          final filtered = state.tasks
              .where((t) => _matches(_filter, t.status))
              .toList(growable: false);
          final waiting = state.tasks.any(
            (t) => t.status == DownloadStatus.waitingWifi,
          );
          return Column(
            children: [
              // v0.1.16: честный ответ «куда попал файл» + быстрый переход.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Card(
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.folder_special_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(
                      s.saveLocationTitle,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    subtitle: Text(
                      settings.downloadTreeUri?.isNotEmpty == true
                          ? s.downloadsStorageTree
                          : s.downloadsStorageNote,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    onTap: () => context.push('/settings'),
                  ),
                ),
              ),
              if (waiting && settings.wifiOnly)
                MaterialBanner(
                  content: Text(s.wifiOnlyBanner),
                  leading: const Icon(Icons.wifi_outlined),
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                  actions: [
                    TextButton(
                      onPressed: () => context.push('/settings'),
                      child: Text(s.settingsTooltip),
                    ),
                  ],
                ),
              // Фильтры-чипы M3 с количеством задач в группе.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (final f in _TasksFilter.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: _filter == f,
                            showCheckmark: false,
                            label: Text(switch (f) {
                              _TasksFilter.all => s.filterAll,
                              _TasksFilter.active => s.filterActive,
                              _TasksFilter.done => s.filterDone,
                              _TasksFilter.failed => s.filterFailed,
                            }),
                            avatar: Icon(switch (f) {
                              _TasksFilter.all => Icons.list_outlined,
                              _TasksFilter.active => Icons.download_outlined,
                              _TasksFilter.done => Icons.check_circle_outline,
                              _TasksFilter.failed => Icons.error_outline,
                            }, size: 18),
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? EmptyState(
                        icon: Icons.filter_list_off,
                        title: s.folderEmptyFiltered,
                        body: '',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 24, top: 4),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) =>
                            _TaskTile(task: filtered[index]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TaskTile extends ConsumerWidget {
  const _TaskTile({required this.task});

  final DownloadTask task;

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

    final statusLabel = switch (task.status) {
      DownloadStatus.queued => s.statusQueued,
      DownloadStatus.waitingWifi => s.statusWaitingWifi,
      DownloadStatus.running => s.statusRunning,
      DownloadStatus.paused => s.statusPaused,
      DownloadStatus.completed => s.statusCompleted,
      DownloadStatus.failed =>
        task.errorCode != null
            ? '${s.statusFailed} · ${_errorLabel(task.errorCode!, s)}'
            : s.statusFailed,
      DownloadStatus.cancelled => s.statusCancelled,
    };

    final kind = const MediaTypeDetector().detect(fileName: task.fileName);
    final icon = switch (kind) {
      MediaKind.image => Icons.image_outlined,
      MediaKind.video => Icons.videocam_outlined,
      MediaKind.audio => Icons.music_note_outlined,
      MediaKind.other => Icons.insert_drive_file_outlined,
    };

    final progress = (task.totalBytes != null && task.totalBytes! > 0)
        ? (task.receivedBytes / task.totalBytes!).clamp(0.0, 1.0)
        : null;

    // Волна 2 (аудит): проценты и ETA в активной карточке — честный
    // ответ «сколько осталось и когда закончится».
    final eta = _etaLabel(
      etaSeconds(task.receivedBytes, task.totalBytes, task.speedBytesPerSec),
      s,
    );
    final subtitle = switch (task.status) {
      DownloadStatus.running =>
        '${format.format(task.receivedBytes)}'
            '${task.totalBytes != null ? ' / ${format.format(task.totalBytes!)}' : ''}'
            '${progress != null ? ' · ${(progress * 100).round()}%' : ''}'
            ' · ${format.format(task.speedBytesPerSec)}${s.perSecond}'
            '${eta != null ? ' · $eta' : ''}',
      DownloadStatus.completed =>
        task.finalPath != null
            ? format.format(task.receivedBytes)
            : s.statusCompleted,
      _ => format.format(task.receivedBytes),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.secondaryContainer,
                child: Icon(
                  icon,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
              title: Text(
                task.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text(statusLabel, style: theme.textTheme.labelMedium),
                  if (task.status == DownloadStatus.running &&
                      progress != null) ...[
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: progress, minHeight: 4),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              trailing: _actions(context, ref, s),
            ),
          ],
        ),
      ),
    );
  }

  /// ETA в человекочитаемом виде; null — данных недостаточно.
  String? _etaLabel(int? seconds, Strings s) {
    if (seconds == null) return null;
    if (seconds < 60) return s.etaSec.replaceAll('{n}', '$seconds');
    if (seconds < 3600) {
      return s.etaMin.replaceAll('{n}', '${(seconds / 60).ceil()}');
    }
    return s.etaHour.replaceAll('{n}', '${(seconds / 3600).ceil()}');
  }

  String _errorLabel(String code, Strings s) => switch (code) {
    'invalidLink' => s.errInvalidLinkTitle,
    'notFound' => s.errNotFoundTitle,
    'accessDenied' => s.errAccessDeniedTitle,
    'passwordRequired' => s.errPasswordTitle,
    'rateLimited' => s.errRateLimitedTitle,
    'network' => s.errNetworkTitle,
    'unsupported' => s.errUnsupportedTitle,
    'providerChanged' => s.errProviderChangedTitle,
    'storage' => s.errStorageTitle,
    _ => s.errNetworkTitle,
  };

  Widget? _actions(BuildContext context, WidgetRef ref, Strings s) {
    final controller = ref.read(downloadsControllerProvider.notifier);
    switch (task.status) {
      case DownloadStatus.running:
        return IconButton(
          tooltip: s.pauseTooltip,
          icon: const Icon(Icons.pause_circle_outline),
          onPressed: () => controller.pause(task.id),
        );
      case DownloadStatus.paused:
      case DownloadStatus.failed:
      case DownloadStatus.cancelled:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: s.retryTaskTooltip,
              icon: const Icon(Icons.refresh_outlined),
              onPressed: () => controller.resume(task.id),
            ),
            IconButton(
              tooltip: s.cancelTooltip,
              icon: const Icon(Icons.close_outlined),
              onPressed: () => controller.remove(task.id),
            ),
          ],
        );
      case DownloadStatus.queued:
      case DownloadStatus.waitingWifi:
        return IconButton(
          tooltip: s.cancelTooltip,
          icon: const Icon(Icons.close_outlined),
          onPressed: () => controller.cancel(task.id),
        );
      case DownloadStatus.completed:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: s.exportTooltip,
              icon: const Icon(Icons.save_alt_outlined),
              onPressed: () async {
                final ok = await controller.exportFile(task);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(ok ? s.exportSuccess : s.exportFailed),
                    ),
                  );
                }
              },
            ),
            IconButton(
              tooltip: s.shareTooltip,
              icon: const Icon(Icons.share_outlined),
              onPressed: () => controller.shareFile(task),
            ),
            IconButton(
              tooltip: s.removeTooltip,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => controller.remove(task.id),
            ),
          ],
        );
    }
  }
}
