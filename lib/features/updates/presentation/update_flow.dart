// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/tokens.dart';
import '../../settings/application/settings_controller.dart';
import '../data/update_service.dart';
import 'update_screen.dart';

/// Поток обновления (раздел 9 плана): проверка → КОМПАКТНЫЙ диалог
/// (версия, размер, кнопки) → отдельный экран с changelog и подробным
/// прогрессом загрузки → проверка подписи/размера/hash → разрешение на
/// установку → системный установщик.
///
/// Фидбек 2026-12-12: «диалог обновления меньше, а changelog и прогресс —
/// в отдельном окне». Диалог подтверждения показывает только версию,
/// размер и действия; примечания и подробный прогресс переехали на
/// [UpdateScreen] (v0.1.33). Диалоги остаются в матовом стекле
/// ([showGlassDialog]) с параметрами из настроек.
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

/// Компактный диалог обновления (v0.1.33): версия + размер + действия.
/// Changelog и подробный прогресс — на отдельном экране [UpdateScreen].
Future<void> _offerUpdate(
  BuildContext context,
  WidgetRef ref,
  UpdateAvailable available,
) async {
  final s = ref.read(stringsProvider);
  final rootNavigator = Navigator.of(context, rootNavigator: true);

  final action = await _glassDialog<String>(
    context,
    ref,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.system_update_outlined),
      title: Text(s.updateAvailableTitle),
      content: Wrap(
        spacing: Ds.s8,
        runSpacing: Ds.s4,
        children: [
          // Версия и размер — M3-бейджи (стадион, secondaryContainer).
          UpdateInfoChip(
            icon: Icons.new_releases_outlined,
            label: available.versionName,
          ),
          UpdateInfoChip(
            icon: Icons.data_usage_outlined,
            label: formatUpdateSize(available.apk.sizeBytes),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop('notes'),
          child: Text(s.updateNotes),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('later'),
          child: Text(s.later),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop('update'),
          child: Text(s.updateAction),
        ),
      ],
    ),
  );
  switch (action) {
    case 'notes':
      // Только посмотреть изменения — без автозапуска загрузки.
      if (context.mounted) {
        rootNavigator.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                UpdateScreen(available: available, autoStart: false),
          ),
        );
      }
    case 'update':
      // Экран обновления: changelog + подробный прогресс, загрузка сразу.
      if (context.mounted) {
        rootNavigator.push(
          MaterialPageRoute<void>(
            builder: (_) => UpdateScreen(available: available, autoStart: true),
          ),
        );
      }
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
