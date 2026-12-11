// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/foundation.dart' show ValueListenable;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/tokens.dart';
import '../../../app/platform_channel.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../application/download_progress.dart';
import '../data/update_service.dart';
import 'release_notes_view.dart';

/// Полный поток обновления (раздел 9 плана): проверка → диалог с примечаниями
/// → загрузка APK (подробный прогресс) → проверка подписи/размера/hash
/// → разрешение на установку → системный установщик. Пользователь
/// подтверждает каждый шаг.
///
/// Фидбек 2026-12-11: диалоги — в контейнере матового стекла
/// ([showGlassDialog]) с параметрами из настроек; загрузка показывает
/// процент, полученные МБ, скорость и оценку оставшегося времени.
Future<void> runUpdateCheck(
  BuildContext context,
  WidgetRef ref, {
  required bool force,
}) async {
  final s = ref.read(stringsProvider);
  final service = ref.read(updateServiceProvider);

  // Без await: диалог закрывается по завершении проверки (ниже).
  _glassDialog<void>(
    context,
    ref,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      content: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 24),
            Expanded(child: Text(s.updateChecking)),
          ],
        ),
      ),
    ),
  );

  // Навигатор захватываем до await (BUG-007): диалог живёт на корневом
  // навигаторе и обязан закрыться, даже если исходный экран ушёл из дерева
  // за время проверки.
  final navigator = Navigator.of(context);
  final result = await service.check(force: force);
  navigator.pop();

  switch (result) {
    case UpdateAvailable():
      LogService.I.info(
        LogCategory.update,
        'update: доступна версия ${result.versionName}',
      );
      if (context.mounted) {
        await _offerUpdate(context, ref, result);
      }
    case UpdateUpToDate():
      LogService.I.info(LogCategory.update, 'update: версия актуальна');
      if (force && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.updateUpToDate)));
      }
    case UpdateUnavailable():
      // v0.1.14: причина сбоя — в журнал (reasonCode: integrity/манифест/
      // network), прежде был голый факт «не удалась» без деталей.
      LogService.I.warn(
        LogCategory.update,
        'update: проверка не удалась — ${result.reasonCode}',
      );
      if (force && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.updateFailed)));
      }
  }
}

/// Диалог обновления в матовом стекле с параметрами пользователя.
Future<T?> _glassDialog<T>(
  BuildContext context,
  WidgetRef ref, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final glass = ref.read(settingsControllerProvider);
  return showGlassDialog<T>(
    context: context,
    enabled: glass.glassEnabled,
    sigma: glass.glassSigma,
    noise: glass.glassNoise,
    barrierDismissible: barrierDismissible,
    builder: builder,
  );
}

Future<void> _offerUpdate(
  BuildContext context,
  WidgetRef ref,
  UpdateAvailable available,
) async {
  final s = ref.read(stringsProvider);
  final proceed = await _glassDialog<bool>(
    context,
    ref,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.system_update_outlined),
      title: Text(s.updateAvailableTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Фидбек 2026-12-11: версия и размер — M3-бейджи (стадион,
            // secondaryContainer) вместо строк текста.
            Wrap(
              spacing: Ds.s8,
              runSpacing: Ds.s4,
              children: [
                _UpdateInfoChip(
                  icon: Icons.new_releases_outlined,
                  label: available.versionName,
                ),
                _UpdateInfoChip(
                  icon: Icons.data_usage_outlined,
                  label: formatUpdateSize(available.apk.sizeBytes),
                ),
              ],
            ),
            if (available.manifest.notes.isNotEmpty) ...[
              const SizedBox(height: Ds.s12),
              Text(
                s.updateNotes,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: Ds.s4),
              // Фидбек 2026-12-11: примечания — раскрывающееся меню секций
              // в стилистике Material 3 приложения (первая раскрыта);
              // markdown рендерится стилями — источник прежней жалобы на
              // «кодировку» (сырой markdown в plain Text) закрыт полностью.
              ReleaseNotesPanel(notes: available.manifest.notes),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(s.later),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(s.updateAction),
        ),
      ],
    ),
  );
  if (proceed != true || !context.mounted) return;

  final service = ref.read(updateServiceProvider);
  // Навигатор и мессенджер захватываем до асинхронных разрывов.
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);

  // Фидбек 2026-12-11: подробный прогресс — процент, получено/всего,
  // скорость и ETA ([DownloadProgressTracker] троттлит обновления UI).
  final tracker = DownloadProgressTracker();
  final progress = ValueNotifier<DownloadProgress?>(
    DownloadProgress(received: 0, total: available.apk.sizeBytes),
  );

  // Без await: диалог живёт до завершения загрузки, закрывается ниже по
  // захваченному навигатору (BUG-007).
  _glassDialog<void>(
    context,
    ref,
    barrierDismissible: false,
    builder: (context) => _DownloadingDialog(
      progress: progress,
      s: s,
      total: available.apk.sizeBytes,
    ),
  );

  String? apkPath;
  try {
    apkPath = await service.downloadApk(
      available,
      onProgress: (received, total) {
        final snapshot = tracker.update(received, total);
        if (snapshot != null) progress.value = snapshot;
      },
    );
  } catch (_) {
    apkPath = null;
  }
  // Диалог загрузки закрываем по захваченному навигатору всегда (BUG-007):
  // context мог размонтироваться за время загрузки APK, но диалог на
  // навигаторе от этого не зависит.
  navigator.pop();
  progress.dispose();

  if (apkPath == null) {
    messenger.showSnackBar(SnackBar(content: Text(s.updateIntegrityFailed)));
    return;
  }

  // Разрешение «Установка неизвестных приложений»: поясняем до перехода
  // в системные настройки; установка подтверждается только в системном UI.
  final canInstall = await DazedPlatform.canRequestPackageInstalls();
  if (!context.mounted) return;
  if (!canInstall) {
    final granted = await _glassDialog<bool>(
      context,
      ref,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.install_mobile_outlined),
        title: Text(s.updateInstallPermission),
        content: Text(s.updateInstallPermissionDesc),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(context).pop(true);
              await DazedPlatform.openInstallPermissionSettings();
            },
            child: Text(s.updateGrantPermission),
          ),
        ],
      ),
    );
    if (granted != true) return;
    // Пользователь вернулся из настроек: предлагаю повторить проверку.
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.checkUpdates)));
    }
    return;
  }

  final started = await service.install(apkPath);
  if (!started && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.updateInstallPermission)));
  }
}

/// Диалог загрузки обновления (фидбек 2026-12-11): детерминированный
/// прогресс-бар + процент, «получено X из Y», скорость и ETA. До первого
/// сэмпла скорости строки просто не показываются (нет данных — нет цифр).
class _DownloadingDialog extends StatelessWidget {
  const _DownloadingDialog({
    required this.progress,
    required this.s,
    required this.total,
  });

  final ValueListenable<DownloadProgress?> progress;
  final Strings s;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: Ds.fontMono,
      fontFeatures: [FontFeature.tabularFigures()],
      color: scheme.onSurfaceVariant,
    );
    return AlertDialog(
      title: Text(s.updateDownloading),
      content: ValueListenableBuilder<DownloadProgress?>(
        valueListenable: progress,
        builder: (context, p, _) {
          final d = p;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                value: d?.fraction,
                minHeight: 6,
                borderRadius: BorderRadius.circular(Ds.s4),
              ),
              const SizedBox(height: Ds.s12),
              if (d != null) ...[
                Row(
                  children: [
                    Text(
                      d.percent != null ? '${d.percent} %' : '',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    if (d.bytesPerSecond != null)
                      Text(
                        '${formatUpdateSize(d.bytesPerSecond!.round())}'
                        '${s.perSecond}',
                        style: mono,
                      ),
                  ],
                ),
                const SizedBox(height: Ds.s4),
                if (total != null)
                  Text(
                    s.updateProgressOf
                        .replaceFirst('{r}', formatUpdateSize(d.received))
                        .replaceFirst('{t}', formatUpdateSize(total!)),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                if (d.etaSeconds != null)
                  Text(
                    s.updateProgressEta.replaceFirst(
                      '{t}',
                      formatEtaSeconds(
                        d.etaSeconds,
                        sec: s.unitEtaSec,
                        min: s.unitEtaMin,
                        hour: s.unitEtaHour,
                      ),
                    ),
                    style: mono,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Автоматическая проверка на старте: с ограничением частоты, без
/// принуждения (никаких принудительных обновлений).
Future<void> runStartupUpdateCheck(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(settingsControllerProvider);
  if (!settings.autoUpdateCheck) return;
  if (!context.mounted) return;
  await runUpdateCheck(context, ref, force: false);
}

/// M3-бейдж диалога обновления: стадион на secondaryContainer с иконкой.
/// Версия и размер занимают одну строку и не сливаются с примечаниями.
class _UpdateInfoChip extends StatelessWidget {
  const _UpdateInfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Ds.s12, vertical: Ds.s4),
      decoration: ShapeDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.6),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: Ds.s16, color: scheme.onSecondaryContainer),
          const SizedBox(width: Ds.s4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
