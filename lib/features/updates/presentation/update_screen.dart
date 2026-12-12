// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/foundation.dart' show ValueListenable;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/frosted_glass.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../application/download_progress.dart';
import '../data/update_service.dart';
import 'release_notes_view.dart';

/// Фаза экрана обновления (v0.1.33): changelog + подробный прогресс
/// переехали сюда из диалога (фидбек: «диалог обновления меньше, а
/// changelog и прогресс — в отдельном окне»).
enum _UpdatePhase { idle, downloading, installing }

/// Экран обновления: примечания к релизу и подробный прогресс загрузки
/// (процент, получено/всего, скорость, ETA) — на отдельной странице;
/// диалог подтверждения остаётся компактным. Загрузка отменяется кнопкой
/// или уходом со экрана (частичный файл удаляется сервисом).
class UpdateScreen extends ConsumerStatefulWidget {
  const UpdateScreen({
    super.key,
    required this.available,
    required this.autoStart,
  });

  /// Найденное обновление (передаётся из диалога, в памяти приложения —
  /// глубоких ссылок на этот экран нет).
  final UpdateAvailable available;

  /// true — открыто по «Обновить»: загрузка начинается сразу.
  /// false — открыто по «Что нового»: пользователь жмёт «Обновить» сам.
  final bool autoStart;

  @override
  ConsumerState<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends ConsumerState<UpdateScreen> {
  _UpdatePhase _phase = _UpdatePhase.idle;
  String? _apkPath;
  bool _cancelRequested = false;

  late final Strings _s = ref.read(stringsProvider);

  // Подробный прогресс: [DownloadProgressTracker] троттлит обновления UI
  // (скорость и ETA считаются между сэмплами).
  final DownloadProgressTracker _tracker = DownloadProgressTracker();
  final ValueNotifier<DownloadProgress?> _progress = ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _download());
    }
  }

  @override
  void dispose() {
    // Уход со экрана во время загрузки — загрузка останавливается
    // (сервис удаляет частичный файл).
    _cancelRequested = true;
    _progress.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    if (_phase != _UpdatePhase.idle) return;
    _cancelRequested = false;
    setState(() => _phase = _UpdatePhase.downloading);
    final service = ref.read(updateServiceProvider);
    String? apkPath;
    try {
      apkPath = await service.downloadApk(
        widget.available,
        onProgress: (received, total) {
          // Троттлинг внутри трекера; после dispose экрана апдейты
          // отбрасываются (сам нотифайер уже закрыт).
          if (!mounted) return;
          final snapshot = _tracker.update(received, total);
          if (snapshot != null) _progress.value = snapshot;
        },
        cancelled: () => _cancelRequested,
      );
    } on UpdateCancelled {
      if (!mounted) return;
      setState(() => _phase = _UpdatePhase.idle);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_s.updateDownloadCancelled)));
      return;
    } catch (_) {
      apkPath = null;
    }
    if (!mounted) return;
    if (apkPath == null) {
      setState(() => _phase = _UpdatePhase.idle);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_s.updateIntegrityFailed)));
      return;
    }
    _apkPath = apkPath;
    await _startInstall();
  }

  Future<void> _startInstall() async {
    final service = ref.read(updateServiceProvider);
    setState(() => _phase = _UpdatePhase.installing);
    // Разрешение «Установка неизвестных приложений»: поясняем до перехода
    // в системные настройки; установка подтверждается только в системном UI.
    final canInstall = await service.canRequestInstall();
    if (!mounted) return;
    if (!canInstall) {
      final granted = await _permissionDialog();
      if (!mounted) return;
      if (granted != true) {
        setState(() => _phase = _UpdatePhase.idle);
        return;
      }
      // Пользователь вернулся из настроек: предлагаю повторить проверку.
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_s.checkUpdates)));
      setState(() => _phase = _UpdatePhase.idle);
      return;
    }
    final started = await service.install(_apkPath!);
    if (!mounted) return;
    if (!started) {
      setState(() => _phase = _UpdatePhase.idle);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_s.updateInstallPermission)));
    }
  }

  /// Пояснение перед переходом в системные настройки разрешений.
  Future<bool?> _permissionDialog() {
    final glass = ref.read(settingsControllerProvider);
    return showGlassDialog<bool>(
      context: context,
      enabled: glass.glassEnabled,
      sigma: glass.glassSigma,
      noise: glass.glassNoise,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.install_mobile_outlined),
        title: Text(_s.updateInstallPermission),
        content: Text(_s.updateInstallPermissionDesc),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_s.cancel),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(context).pop(true);
              final service = ref.read(updateServiceProvider);
              await service.openInstallPermissionSettings();
            },
            child: Text(_s.updateGrantPermission),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final available = widget.available;

    return Scaffold(
      appBar: AppBar(title: Text(s.updateScreenTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Ds.s16, Ds.s12, Ds.s16, Ds.s24),
        children: [
          // Шапка: версия и размер — те же M3-бейджи, что были в диалоге.
          Wrap(
            spacing: Ds.s8,
            runSpacing: Ds.s4,
            children: [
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
          if (available.manifest.notes.isNotEmpty) ...[
            const SizedBox(height: Ds.s16),
            Text(s.updateNotes, style: theme.textTheme.titleSmall),
            const SizedBox(height: Ds.s4),
            // Changelog — раскрывающееся меню секций (v0.1.31): первая
            // раскрыта, остальные — тапом.
            ReleaseNotesPanel(notes: available.manifest.notes),
          ],
          const SizedBox(height: Ds.s16),
          // Прогресс/CTA — нижний блок экрана.
          _ActionArea(
            phase: _phase,
            progress: _progress,
            total: available.apk.sizeBytes,
            s: s,
            onUpdate: _download,
            onCancel: () => _cancelRequested = true,
          ),
        ],
      ),
    );
  }
}

/// Нижний блок экрана: кнопка «Обновить» / прогресс с отменой /
/// «запускаем установку».
class _ActionArea extends StatelessWidget {
  const _ActionArea({
    required this.phase,
    required this.progress,
    required this.total,
    required this.s,
    required this.onUpdate,
    required this.onCancel,
  });

  final _UpdatePhase phase;
  final ValueListenable<DownloadProgress?> progress;
  final int? total;
  final Strings s;
  final VoidCallback onUpdate;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    switch (phase) {
      case _UpdatePhase.idle:
        return Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: onUpdate,
            icon: const Icon(Icons.download_outlined),
            label: Text(s.updateAction),
          ),
        );
      case _UpdatePhase.installing:
        return Row(
          children: [
            const SizedBox(
              width: Ds.s16,
              height: Ds.s16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: Ds.s12),
            Text(s.updateStartingInstall),
          ],
        );
      case _UpdatePhase.downloading:
        // Подробный прогресс (v0.1.31): процент, получено/всего, скорость
        // и ETA + кнопка отмены.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<DownloadProgress?>(
              valueListenable: progress,
              builder: (context, p, _) =>
                  _ProgressBody(progress: p, total: total, s: s),
            ),
            const SizedBox(height: Ds.s12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: onCancel, child: Text(s.cancel)),
            ),
          ],
        );
    }
  }
}

/// Тело подробного прогресса — прежний контент диалога загрузки
/// (v0.1.31), переехавший на экран.
class _ProgressBody extends StatelessWidget {
  const _ProgressBody({
    required this.progress,
    required this.total,
    required this.s,
  });

  final DownloadProgress? progress;
  final int? total;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = progress;
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: Ds.fontMono,
      fontFeatures: [FontFeature.tabularFigures()],
      color: scheme.onSurfaceVariant,
    );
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
  }
}

/// M3-бейдж: стадион на secondaryContainer с иконкой. Раньше был
/// приватным в update_flow — теперь живёт тут (шапка экрана) и
/// импортируется компактным диалогом.
class UpdateInfoChip extends StatelessWidget {
  const UpdateInfoChip({super.key, required this.icon, required this.label});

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
