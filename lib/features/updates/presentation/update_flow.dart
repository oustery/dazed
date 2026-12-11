// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../design_system/tokens.dart';
import '../../../app/platform_channel.dart';
import '../../settings/application/settings_controller.dart';
import '../data/update_service.dart';
import 'release_notes_view.dart';

/// Полный поток обновления (раздел 9 плана): проверка → диалог с примечаниями
/// → загрузка APK → проверка подписи/размера/hash → разрешение на установку
/// → системный установщик. Пользователь подтверждает каждый шаг.
Future<void> runUpdateCheck(
  BuildContext context,
  WidgetRef ref, {
  required bool force,
}) async {
  final s = ref.read(stringsProvider);
  final service = ref.read(updateServiceProvider);

  showDialog<void>(
    context: context,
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

Future<void> _offerUpdate(
  BuildContext context,
  WidgetRef ref,
  UpdateAvailable available,
) async {
  final s = ref.read(stringsProvider);
  final proceed = await showDialog<bool>(
    context: context,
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

  // Диалог загрузки (неопределённый прогресс: размер уже показан).
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(s.updateDownloading),
      content: const LinearProgressIndicator(),
    ),
  );

  String? apkPath;
  try {
    apkPath = await service.downloadApk(
      available,
      onProgress: (received, total) {},
    );
  } catch (_) {
    apkPath = null;
  }
  // Диалог загрузки закрываем по захваченному навигатору всегда (BUG-007):
  // context мог размонтироваться за время загрузки APK, но диалог на
  // навигаторе от этого не зависит.
  navigator.pop();

  if (apkPath == null) {
    messenger.showSnackBar(SnackBar(content: Text(s.updateIntegrityFailed)));
    return;
  }

  // Разрешение «Установка неизвестных приложений»: поясняем до перехода
  // в системные настройки; установка подтверждается только в системном UI.
  final canInstall = await DazedPlatform.canRequestPackageInstalls();
  if (!context.mounted) return;
  if (!canInstall) {
    final granted = await showDialog<bool>(
      context: context,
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
