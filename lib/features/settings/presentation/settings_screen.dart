// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../core/media/preview_cache.dart';
import '../../../core/network/doh_resolver.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../library/application/library_controller.dart';
import '../../library/data/library_transfer.dart';
import '../../settings/application/settings_controller.dart';
import '../../../app/platform_channel.dart';
import '../../updates/presentation/update_flow.dart';
import 'log_screen.dart';

/// Экран «Настройки»: тема, язык, кеш, сеть, приватность, версия,
/// ручная проверка обновления (раздел 3 плана).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  // v0.1.15: инициализация перенесена из late final-инициализатора в
  // initState. Прежний вариант (late final ... = TextEditingController(
  // text: ref.read(...))) создавал контроллер в момент ПЕРВОГО обращения
  // к полю; если пользователь ни разу не открыл ветку «Свой» DoH, первым
  // обращением было dispose() экрана — и ref.read выполнялся на уже
  // disposed-элементе («Cannot use ref after the widget was disposed»,
  // 4× в полевом логе v0.1.14: #61/#82/#128/#168, каждый раз после
  // закрытия настроек). В initState ref доступен по контракту Riverpod.
  late final TextEditingController _dohUrlController;
  bool _dohUrlValid = true;

  @override
  void initState() {
    super.initState();
    _dohUrlController = TextEditingController(
      text: ref.read(settingsControllerProvider).dohCustomUrl,
    );
  }

  @override
  void dispose() {
    _dohUrlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(s.settingsTitle)),
      body: ListView(
        children: [
          _SectionHeader(s.sectionAppearance),
          ListTile(
            leading: const Icon(Icons.dark_mode_outlined),
            title: Text(s.themeLabel),
            trailing: SegmentedButton<ThemeMode>(
              // Аудит видео: сегменты без подписей не растягиваются —
              // тройка иконок помещается в trailing любой строки.
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.settings_suggest_outlined),
                  tooltip: 'Auto',
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  tooltip: 'Light',
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  tooltip: 'Dark',
                ),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (set) => controller.setThemeMode(set.first),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.language_outlined),
            title: Text(s.languageLabel),
            trailing: SegmentedButton<AppLanguage>(
              segments: [
                ButtonSegment(
                  value: AppLanguage.system,
                  label: Text(s.languageSystem),
                ),
                const ButtonSegment(
                  value: AppLanguage.russian,
                  label: Text('RU'),
                ),
                const ButtonSegment(
                  value: AppLanguage.english,
                  label: Text('EN'),
                ),
              ],
              selected: {settings.language},
              onSelectionChanged: (set) => controller.setLanguage(set.first),
            ),
          ),
          _SectionHeader(s.sectionNetwork),
          SwitchListTile(
            secondary: const Icon(Icons.wifi_outlined),
            title: Text(s.wifiOnly),
            subtitle: Text(s.wifiOnlyDesc),
            value: settings.wifiOnly,
            onChanged: (v) => controller.setWifiOnly(v),
          ),
          // R-17: DoH-резолвер. Пресет выбирается сегментами; для «Свой»
          // появляется поле адреса. Применяется к сети сразу (DohGate).
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: Text(s.dohLabel),
            // Волна 2 (аудит): список DNS-пресетов с адресами —
            // пользователь видит, куда уходят запросы.
            subtitle: Text(s.dohListDesc),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Ds.s16, 0, Ds.s16, 0),
            child: SegmentedButton<DohPreset>(
              // Аудит видео: подпись «Выключен» переносилась на три
              // строки («Вык/лю/чен») — у сегментов однострочный лейбл
              // и запрет переполнения.
              segments: [
                ButtonSegment(
                  value: DohPreset.off,
                  label: Text(
                    s.dohOff,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  icon: const Icon(Icons.public_off_outlined),
                ),
                const ButtonSegment(
                  value: DohPreset.cloudflare,
                  label: Text('CF'),
                ),
                const ButtonSegment(value: DohPreset.google, label: Text('G')),
                ButtonSegment(
                  value: DohPreset.custom,
                  label: Text(
                    s.dohCustom,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
              selected: {settings.dohPreset},
              onSelectionChanged: (set) {
                HapticFeedback.selectionClick();
                controller.setDoh(set.first);
              },
            ),
          ),
          if (settings.dohPreset == DohPreset.custom)
            Padding(
              padding: const EdgeInsets.fromLTRB(Ds.s16, Ds.s8, Ds.s16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _dohUrlController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      hintText: s.dohCustomHint,
                      errorText: _dohUrlValid ? null : s.dohCustomInvalid,
                    ),
                    onChanged: (v) {
                      setState(() {
                        _dohUrlValid = isValidDohUrl(v);
                      });
                      if (_dohUrlValid) {
                        controller.setDoh(DohPreset.custom, customUrl: v);
                      }
                    },
                  ),
                ],
              ),
            ),
          _SectionHeader(s.sectionStorage),
          // Слайдер в подзаголовке: на узких экранах заголовок
          // «Лимит кеша предпросмотров» не сжимается до вертикального
          // переноса (скриншоты v0.1.1).
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: Text(s.cacheLimit),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.cacheLimitDesc),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        min: 128,
                        max: 2048,
                        divisions: 15,
                        label: '${settings.cacheLimitMb} ${s.unitMb}',
                        value: settings.cacheLimitMb.toDouble(),
                        onChanged: (v) => controller.setCacheLimitMb(v.round()),
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        '${settings.cacheLimitMb} ${s.unitMb}',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: Text(s.clearCache),
            subtitle: Text(s.clearCacheDesc),
            trailing: FutureBuilder<int>(
              future: _cacheSize(),
              builder: (context, snapshot) => Text(
                snapshot.data == null
                    ? ''
                    : '${(snapshot.data! / (1024 * 1024)).round()} ${s.unitMb}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
            onTap: () async {
              // Волна 2 (аудит): необратимое действие — с подтверждением.
              // Messenger захватывается до async-разрыва (use_build_context).
              final messenger = ScaffoldMessenger.of(context);
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  icon: const Icon(Icons.cleaning_services_outlined),
                  title: Text(s.clearCacheConfirmTitle),
                  content: Text(s.clearCacheConfirmBody),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: Text(s.cancel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: Text(s.ok),
                    ),
                  ],
                ),
              );
              if (confirmed != true) return;
              await _clearCache();
              if (!mounted) return;
              messenger.showSnackBar(SnackBar(content: Text(s.cacheCleared)));
              setState(() {});
            },
          ),
          // v0.1.16 (волна 1 аудита): честный ответ «куда попадает файл».
          ListTile(
            leading: const Icon(Icons.folder_copy_outlined),
            title: Text(s.saveLocationTitle),
            subtitle: Text(
              settings.downloadTreeUri?.isNotEmpty == true
                  ? s.saveLocationTree
                  : s.saveLocationApp,
            ),
            onTap: () => _showSaveLocationSheet(context, ref, s),
          ),
          // R-24: перенос библиотеки между устройствами (системный выбор
          // файлов). Источники — секрет доступа: содержимое файла то же,
          // что и локальный JSON, и не покидает устройство пользователя,
          // кроме как в выбранный им файл.
          _SectionHeader(s.libraryTitle),
          ListTile(
            leading: const Icon(Icons.ios_share_outlined),
            title: Text(s.exportLibrary),
            subtitle: Text(s.exportLibraryDesc),
            onTap: () => _exportLibrary(context),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt_outlined),
            title: Text(s.importLibrary),
            subtitle: Text(s.importLibraryDesc),
            onTap: () => _importLibrary(context),
          ),
          _SectionHeader(s.sectionDiagnostics),
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text(s.logTitle),
            subtitle: Text(s.logDesc),
            trailing: ListenableBuilder(
              listenable: LogService.I,
              builder: (context, _) => Text(
                '${LogService.I.entries.length}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (context) => const LogScreen()),
            ),
          ),
          _SectionHeader(s.sectionAbout),
          SwitchListTile(
            secondary: const Icon(Icons.system_update_outlined),
            // Не дублируем название кнопки «Проверить обновления» ниже.
            title: Text(s.autoUpdateTitle),
            subtitle: Text(s.updatesDesc),
            value: settings.autoUpdateCheck,
            onChanged: (v) => controller.setAutoUpdateCheck(v),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(s.versionLabel),
            subtitle: FutureBuilder<String>(
              future: DazedPlatform.installedVersionName(),
              builder: (context, snapshot) => Text(snapshot.data ?? '…'),
            ),
            trailing: TextButton(
              onPressed: () => _checkUpdates(context),
              child: Text(s.checkUpdates),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(s.licensesLabel),
            // Версия фактическая, а не зашитая константой.
            onTap: () async {
              final version = await DazedPlatform.installedVersionName();
              if (!context.mounted) return;
              showLicensePage(
                context: context,
                applicationName: s.appName,
                applicationVersion: version,
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.all(Ds.s16),
            child: Text(
              s.privacyNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<int> _cacheSize() async {
    try {
      final cache = await ref.read(previewCacheProvider.future);
      return await cache.currentSize();
    } catch (_) {
      return 0;
    }
  }

  /// v0.1.16: выбор места сохранения (SAF) или возврат в папку приложения.
  Future<void> _showSaveLocationSheet(
    BuildContext context,
    WidgetRef ref,
    Strings s,
  ) async {
    final controller = ref.read(settingsControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.saveLocationTitle,
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              s.saveLocationHint,
              style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.folder_open_outlined),
              label: Text(s.saveLocationPick),
              onPressed: () async {
                Navigator.of(sheetContext).pop();
                final uri = await DazedPlatform.pickDownloadDir();
                if (uri == null || uri.isEmpty) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(s.saveLocationSetFail)),
                  );
                  return;
                }
                controller.setDownloadTreeUri(uri);
                messenger.showSnackBar(
                  SnackBar(content: Text(s.saveLocationSet)),
                );
              },
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                Navigator.of(sheetContext).pop();
                controller.setDownloadTreeUri(null);
              },
              child: Text(s.saveLocationReset),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _clearCache() async {
    try {
      final cache = await ref.read(previewCacheProvider.future);
      await cache.clear();
    } catch (_) {
      // Хранилище недоступно — не критично.
    }
  }

  Future<void> _checkUpdates(BuildContext context) async {
    await runUpdateCheck(context, ref, force: true);
  }

  /// R-24: экспорт библиотеки через системный «сохранить файл».
  Future<void> _exportLibrary(BuildContext context) async {
    final s = ref.read(stringsProvider);
    final messenger = ScaffoldMessenger.of(context);
    final json = ref.read(libraryControllerProvider.notifier).exportJson();
    final saved = await ref
        .read(libraryFilePortProvider)
        .saveExport(fileName: 'dazed-library-export.json', content: json);
    if (!saved) return;
    messenger.showSnackBar(SnackBar(content: Text(s.exportSaved)));
  }

  /// R-24: импорт библиотеки из выбранного файла (дедупликация по publicId).
  Future<void> _importLibrary(BuildContext context) async {
    final s = ref.read(stringsProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final raw = await ref.read(libraryFilePortProvider).pickJson();
      if (raw == null) return;
      final result = await ref
          .read(libraryControllerProvider.notifier)
          .importJson(raw);
      if (result is ImportFailure) {
        messenger.showSnackBar(SnackBar(content: Text(s.importFailed)));
        return;
      }
      final text = s.importDone
          .replaceAll('{n}', '${result.added}')
          .replaceAll('{d}', '${result.duplicates}');
      messenger.showSnackBar(SnackBar(content: Text(text)));
    } on FormatException {
      messenger.showSnackBar(SnackBar(content: Text(s.importFailed)));
    }
  }
}

/// Разделитель секций.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
