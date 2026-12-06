import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media/media_type.dart';
import '../../../core/util/file_size.dart';
import '../../../design_system/components.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../application/downloads_controller.dart';
import '../domain/download_task.dart';

/// Экран «Загрузки»: активные/завершённые/ошибки, скорость и прогресс,
/// действия очереди, экспорт и доступность файла после экспорта.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsControllerProvider);
    final downloads = ref.watch(downloadsControllerProvider);

    return Scaffold(
      appBar: AppBar(title: Text(s.downloadsTitle)),
      body: downloads.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorBanner(
          title: s.errorTitle,
          message: s.errStorageBody,
          onRetry: () => ref.invalidate(downloadsControllerProvider),
          retryLabel: s.retry,
        ),
        data: (state) {
          if (state.tasks.isEmpty) {
            return EmptyState(
              icon: Icons.download_outlined,
              title: s.downloadsEmptyTitle,
              body: s.downloadsEmptyBody,
            );
          }
          final waiting = state.tasks.any(
            (t) => t.status == DownloadStatus.waitingWifi,
          );
          return Column(
            children: [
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
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24, top: 4),
                  itemCount: state.tasks.length,
                  itemBuilder: (context, index) =>
                      _TaskTile(task: state.tasks[index]),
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

    final subtitle = switch (task.status) {
      DownloadStatus.running =>
        '${format.format(task.receivedBytes)}'
            '${task.totalBytes != null ? ' / ${format.format(task.totalBytes!)}' : ''}'
            ' · ${format.format(task.speedBytesPerSec)}${s.perSecondSuffix}',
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

/// Проверка существования файла для показа доступности после экспорта.
Future<bool> fileExists(String? path) async {
  if (path == null) return false;
  return File(path).exists();
}
