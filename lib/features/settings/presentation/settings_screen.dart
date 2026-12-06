import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/preview_cache.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../../../app/platform_channel.dart';
import '../../updates/presentation/update_flow.dart';

/// Экран «Настройки»: тема, язык, кеш, сеть, приватность, версия,
/// ручная проверка обновления (раздел 3 плана).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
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
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.settings_suggest_outlined),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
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
          _SectionHeader(s.sectionStorage),
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: Text(s.cacheLimit),
            subtitle: Text(s.cacheLimitDesc),
            trailing: SizedBox(
              width: 150,
              child: Slider(
                min: 128,
                max: 2048,
                divisions: 15,
                label: '${settings.cacheLimitMb} ${s.unitMb}',
                value: settings.cacheLimitMb.toDouble(),
                onChanged: (v) => controller.setCacheLimitMb(v.round()),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: Text(s.clearCache),
            subtitle: Text(s.cacheSizeLabel),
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
              final messenger = ScaffoldMessenger.of(context);
              await _clearCache();
              if (!mounted) return;
              messenger.showSnackBar(SnackBar(content: Text(s.cacheCleared)));
              setState(() {});
            },
          ),
          _SectionHeader(s.sectionAbout),
          SwitchListTile(
            secondary: const Icon(Icons.system_update_outlined),
            title: Text(s.checkUpdates),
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
            onTap: () => showLicensePage(
              context: context,
              applicationName: s.appName,
              applicationVersion: '0.1.0',
            ),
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
