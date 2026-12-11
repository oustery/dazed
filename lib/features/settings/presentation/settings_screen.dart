// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../core/media/preview_cache.dart';
import '../../../core/network/doh_resolver.dart';
import '../../../design_system/components.dart';
import '../../../design_system/customization.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../library/application/library_controller.dart';
import '../../library/data/library_transfer.dart';
import '../../settings/application/settings_controller.dart';
import '../../../app/platform_channel.dart';
import '../../updates/presentation/update_flow.dart';
import 'log_screen.dart';

/// Экран «Настройки» по макету CloudBox M3: секционные карточки
/// (rounded-md 16 на surface-container с hairline-разделителями),
/// стадион-сегментные группы с галочкой, кастомный переключатель,
/// слайдер лимита кеша с mono-значением, пилюли-бейджи.
///
/// Функционально то же, что прежде: тема, язык, Wi-Fi-only, DoH,
/// кеш, место сохранения, экспорт/импорт, журнал, обновления (3 плана).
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
        padding: const EdgeInsets.fromLTRB(Ds.s16, Ds.s4, Ds.s16, Ds.s32),
        children: [
          _SectionHeader(s.sectionAppearance),
          _SectionCard(
            children: [
              // Тема (макет: заголовок над сегментами — «стек» не давит
              // сегменты на узких экранах).
              _SegmentRow(
                icon: Icons.dark_mode_outlined,
                title: s.themeLabel,
                segments: [
                  DazedSegment(ThemeMode.system, s.themeAuto),
                  DazedSegment(
                    ThemeMode.light,
                    s.themeLight,
                    icon: Icons.light_mode_outlined,
                  ),
                  DazedSegment(
                    ThemeMode.dark,
                    s.themeDark,
                    icon: Icons.dark_mode_outlined,
                  ),
                ],
                selected: settings.themeMode,
                onChanged: (mode) {
                  HapticFeedback.selectionClick();
                  controller.setThemeMode(mode);
                },
              ),
              _SegmentRow(
                icon: Icons.language_outlined,
                title: s.languageLabel,
                segments: [
                  DazedSegment(AppLanguage.system, s.languageSystem),
                  const DazedSegment(AppLanguage.russian, 'RU'),
                  const DazedSegment(AppLanguage.english, 'EN'),
                ],
                selected: settings.language,
                onChanged: (lang) {
                  HapticFeedback.selectionClick();
                  controller.setLanguage(lang);
                },
              ),
              // Фидбек 2026-12-10 (п.7): выбор шрифта интерфейса.
              _SegmentRow(
                icon: Icons.font_download_outlined,
                title: s.fontLabel,
                segments: [
                  DazedSegment(UiFont.system, s.fontSystem),
                  const DazedSegment(UiFont.inter, 'Inter'),
                  const DazedSegment(UiFont.manrope, 'Manrope'),
                  const DazedSegment(UiFont.jetbrainsMono, 'JetBrains'),
                ],
                selected: settings.uiFont,
                onChanged: (font) {
                  HapticFeedback.selectionClick();
                  controller.setUiFont(font);
                },
              ),
              // Фидбек 2026-12-11: вариант иконки приложения — «Orbit» и
              // «Prism» вместо прежних Onyx/Aurora/Sunset (activity-alias).
              _SegmentRow(
                icon: Icons.apps_outlined,
                title: s.iconLabel,
                subtitle: s.iconHint,
                segments: [
                  DazedSegment(AppIconVariant.dazed, s.iconDefault),
                  const DazedSegment(AppIconVariant.orbit, 'Orbit'),
                  const DazedSegment(AppIconVariant.prism, 'Prism'),
                ],
                selected: settings.appIcon,
                onChanged: (variant) {
                  HapticFeedback.selectionClick();
                  _changeAppIcon(context, s, variant);
                },
              ),
              // Фидбек п.8: тема «матовое шумовое стекло» — вкл/выкл,
              // подробные настройки и живой предпросмотр.
              _SwitchRow(
                icon: Icons.ac_unit_outlined,
                title: s.glassLabel,
                subtitle: s.glassDesc,
                value: settings.glassEnabled,
                onChanged: controller.setGlassEnabled,
              ),
              if (settings.glassEnabled) ...[
                _SliderRow(
                  icon: Icons.blur_on_outlined,
                  title: s.glassSigma,
                  subtitle: '',
                  valueText: '${settings.glassSigma.round()}',
                  value: settings.glassSigma,
                  min: 0,
                  max: 30,
                  divisions: 10,
                  label: '${settings.glassSigma.round()}',
                  onChanged: controller.setGlassSigma,
                ),
                _SliderRow(
                  icon: Icons.grain_outlined,
                  title: s.glassNoise,
                  subtitle: '',
                  valueText: '${(settings.glassNoise * 100).round()}%',
                  value: settings.glassNoise,
                  min: 0,
                  max: 0.6,
                  divisions: 6,
                  label: '${(settings.glassNoise * 100).round()}%',
                  onChanged: controller.setGlassNoise,
                ),
                _GlassPreview(
                  label: s.glassPreview,
                  enabled: settings.glassEnabled,
                  sigma: settings.glassSigma,
                  noise: settings.glassNoise,
                ),
              ],
            ],
          ),
          _SectionHeader(s.sectionNetwork),
          _SectionCard(
            children: [
              _SwitchRow(
                icon: Icons.wifi_outlined,
                title: s.wifiOnly,
                subtitle: s.wifiOnlyDesc,
                value: settings.wifiOnly,
                onChanged: controller.setWifiOnly,
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SegmentRow(
                    icon: Icons.dns_outlined,
                    title: s.dohLabel,
                    subtitle: s.dohListDesc,
                    // Аудит видео: у сегментов однострочный лейбл и запрет
                    // переполнения; макет — короткое «Выкл» (4 колонки).
                    segments: [
                      DazedSegment(DohPreset.off, s.dohOffShort),
                      const DazedSegment(DohPreset.cloudflare, 'Cloudflare'),
                      const DazedSegment(DohPreset.google, 'Google'),
                      DazedSegment(
                        DohPreset.custom,
                        s.dohCustom,
                        icon: Icons.edit_outlined,
                      ),
                    ],
                    selected: settings.dohPreset,
                    minHeight: 38,
                    onChanged: (preset) {
                      HapticFeedback.selectionClick();
                      controller.setDoh(preset);
                    },
                  ),
                  if (settings.dohPreset == DohPreset.custom)
                    Padding(
                      padding: const EdgeInsets.only(top: Ds.s12),
                      child: TextField(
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
                    ),
                ],
              ),
            ],
          ),
          _SectionHeader(s.sectionStorage),
          _SectionCard(
            children: [
              // Лимит кеша: mono-значение справа от заголовка, слайдер
              // на всю ширину ниже (макет), не в подзаголовке.
              _SliderRow(
                icon: Icons.storage_outlined,
                title: s.cacheLimit,
                subtitle: s.cacheLimitDesc,
                valueText: '${settings.cacheLimitMb} ${s.unitMb}',
                value: settings.cacheLimitMb.toDouble(),
                min: 128,
                max: 2048,
                divisions: 15,
                label: '${settings.cacheLimitMb} ${s.unitMb}',
                onChanged: (v) => controller.setCacheLimitMb(v.round()),
              ),
              _ActionRow(
                icon: Icons.cleaning_services_outlined,
                title: s.clearCache,
                subtitle: s.clearCacheDesc,
                onTap: () => _confirmClearCache(context, s),
                trailing: FutureBuilder<int>(
                  future: _cacheSize(),
                  builder: (context, snapshot) => _MonoBadge(
                    snapshot.data == null
                        ? '…'
                        : '${(snapshot.data! / (1024 * 1024)).round()} ${s.unitMb}',
                  ),
                ),
              ),
              // v0.1.16 (волна 1 аудита): честный ответ «куда попадает файл».
              _ActionRow(
                icon: Icons.folder_open_outlined,
                title: s.saveLocationTitle,
                subtitle: settings.downloadTreeUri?.isNotEmpty == true
                    ? s.saveLocationTree
                    : s.saveLocationApp,
                onTap: () => _showSaveLocationSheet(context, ref, s),
              ),
            ],
          ),
          // Макет: единая секция библиотеки и диагностики.
          _SectionHeader(s.sectionLibraryDiagnostics),
          _SectionCard(
            children: [
              // R-24: перенос библиотеки между устройствами (системный
              // выбор файлов). Источники — секрет доступа: содержимое
              // файла то же, что и локальный JSON.
              _ActionRow(
                icon: Icons.upload_outlined,
                title: s.exportLibrary,
                subtitle: s.exportLibraryDesc,
                onTap: () => _exportLibrary(context),
              ),
              _ActionRow(
                icon: Icons.download_outlined,
                title: s.importLibrary,
                subtitle: s.importLibraryDesc,
                onTap: () => _importLibrary(context),
              ),
              _ActionRow(
                icon: Icons.receipt_long_outlined,
                title: s.logTitle,
                subtitle: s.logDesc,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => const LogScreen(),
                  ),
                ),
                trailing: ListenableBuilder(
                  listenable: LogService.I,
                  builder: (context, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MonoBadge('${LogService.I.entries.length}', round: true),
                      _chevron(theme),
                    ],
                  ),
                ),
              ),
            ],
          ),
          _SectionHeader(s.sectionAbout),
          _SectionCard(
            children: [
              _SwitchRow(
                icon: Icons.system_update_outlined,
                title: s.autoUpdateTitle,
                subtitle: s.updatesDesc,
                value: settings.autoUpdateCheck,
                onChanged: controller.setAutoUpdateCheck,
              ),
              _ActionRow(
                icon: Icons.info_outline,
                title: s.versionLabel,
                subtitle: null,
                onTap: () => _checkUpdates(context),
                subtitleFuture: DazedPlatform.installedVersionName(),
                trailing: FilledButton.tonal(
                  onPressed: () => _checkUpdates(context),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: Ds.s16),
                  ),
                  child: Text(s.checkUpdates),
                ),
              ),
              _ActionRow(
                icon: Icons.verified_user_outlined,
                title: s.licensesLabel,
                subtitle: null,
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
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Ds.s4, Ds.s8, Ds.s4, 0),
            child: Text(
              s.privacyNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chevron(ThemeData theme) => Icon(
    Icons.chevron_right_outlined,
    size: 20,
    color: theme.colorScheme.onSurfaceVariant,
  );

  Future<int> _cacheSize() async {
    try {
      final cache = await ref.read(previewCacheProvider.future);
      return await cache.currentSize();
    } catch (_) {
      return 0;
    }
  }

  /// Волна 2 (аудит): необратимая очистка кеша — с подтверждением.
  /// Фидбек п.7 (исправление): выбор сохраняется, платформа переключает
  /// activity-alias; при успехе приложение перезапускается — лаунчер
  /// гарантированно показывает выбранный значок (раньше канал отвечал
  /// notImplemented и иконка не менялась вовсе). При сбое выбор остаётся
  /// сохранённым и применяется при следующем старте (app.dart).
  Future<void> _changeAppIcon(
    BuildContext context,
    Strings s,
    AppIconVariant variant,
  ) async {
    // Messenger захватывается до async-разрыва (use_build_context).
    final messenger = ScaffoldMessenger.of(context);
    final applied = await ref
        .read(settingsControllerProvider.notifier)
        .setAppIcon(variant);
    if (!mounted) return;
    if (!applied) {
      messenger.showSnackBar(SnackBar(content: Text(s.iconApplyFailed)));
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(s.iconAppliedRestart)));
    // Снекбар успевает отрисоваться, затем платформа перезапускает процесс
    // (main-looper колбэк в MainActivity.scheduleRelaunch).
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;
    await DazedPlatform.restartApp();
  }

  Future<void> _confirmClearCache(BuildContext context, Strings s) async {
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
  }

  /// v0.1.16: выбор места сохранения (SAF) или возврат в папку приложения.
  Future<void> _showSaveLocationSheet(
    BuildContext context,
    WidgetRef ref,
    Strings s,
  ) async {
    final controller = ref.read(settingsControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    // Фидбек 2026-12-11: bottom sheet в матовом стекле (tint 90% — правило
    // «sheet» из frosted_glass.dart), параметры стекла из настроек.
    final glass = ref.read(settingsControllerProvider);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => GlassSurface(
        enabled: glass.glassEnabled,
        sigma: glass.glassSigma,
        noise: glass.glassNoise,
        radius: 28,
        tintOpacity: 0.90,
        child: Padding(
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

/// Секция макета: карточка rounded-md 16 на surface-container,
/// между блоками — hairline-разделители outline-variant/30.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: 0.3),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(Ds.r16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) divider,
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Заголовок секции (макет: label-md цветом primary).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ds.s4, Ds.s16, Ds.s4, Ds.s8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

/// Строка «иконка + заголовок (+ подпись)» — база всех блоков.
class _RowBase extends StatelessWidget {
  const _RowBase({
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitleFuture,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Future<String>? subtitleFuture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: Ds.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (subtitleFuture != null)
                FutureBuilder<String>(
                  future: subtitleFuture,
                  builder: (context, snapshot) => Text(
                    snapshot.data ?? '…',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: Ds.fontMono,
                      fontSize: Ds.monoFontSize,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Блок «сегменты»: заголовок над стадион-группой (макет), чтобы группа
/// не сжимала заголовок на узких экранах.
class _SegmentRow<T> extends StatelessWidget {
  const _SegmentRow({
    required this.icon,
    required this.title,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.subtitle,
    this.minHeight = 40,
  });

  final IconData icon;
  final String title;
  final List<DazedSegment<T>> segments;
  final T? selected;
  final ValueChanged<T>? onChanged;
  final String? subtitle;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Ds.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RowBase(icon: icon, title: title, subtitle: subtitle),
          const SizedBox(height: Ds.s12),
          DazedSegmented<T>(
            segments: segments,
            selected: selected,
            onChanged: onChanged,
            minHeight: minHeight,
          ),
        ],
      ),
    );
  }
}

/// Строка с переключателем (макет: иконка, текст, DazedSwitch).
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(Ds.s16),
        child: Row(
          children: [
            Expanded(
              child: _RowBase(icon: icon, title: title, subtitle: subtitle),
            ),
            const SizedBox(width: Ds.s12),
            DazedSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Блок слайдера (макет: заголовок + mono-значение справа, слайдер ниже).
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(Ds.s16),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _RowBase(icon: icon, title: title, subtitle: subtitle),
              ),
              const SizedBox(width: Ds.s12),
              Text(
                valueText,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: Ds.fontMono,
                  fontSize: Ds.monoFontSize,
                  color: theme.colorScheme.primary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: Ds.s8),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              activeTrackColor: theme.colorScheme.primary,
              inactiveTrackColor: theme.colorScheme.surfaceContainerHighest,
              thumbColor: theme.colorScheme.primary,
              overlayColor: theme.colorScheme.primary.withValues(alpha: 0.2),
            ),
            child: Slider(
              min: min,
              max: max,
              divisions: divisions,
              label: label,
              value: value,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// Строка-действие (макет: иконка + текст + бейдж/шеврон, тап по всей
/// строке; сплит-хитзона — трейлинг-виджет обрабатывает свои тапы сам).
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.subtitleFuture,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Future<String>? subtitleFuture;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(Ds.s16),
        child: Row(
          children: [
            Expanded(
              child: _RowBase(
                icon: icon,
                title: title,
                subtitle: subtitle,
                subtitleFuture: subtitleFuture,
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Ds.s12),
              trailing!,
            ] else
              Icon(
                Icons.chevron_right_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}

/// Mono-бейдж (макет: пилюля на surface-container-highest — размер кеша,
/// счётчик журнала; табличные цифры для ровного столбца значений).
class _MonoBadge extends StatelessWidget {
  const _MonoBadge(this.text, {this.round = false});

  final String text;

  /// true — стадион (счётчики), false — rounded-sm 8 (значения с единицами).
  final bool round;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Ds.s8, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(round ? Ds.minTouchTarget : Ds.r8),
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          fontFamily: Ds.fontMono,
          fontSize: Ds.monoFontSize,
          color: theme.colorScheme.onSurfaceVariant,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Фидбек 2026-12-10 (п.8): живой предпросмотр темы стекла — панель
/// GlassSurface поверх пёстрой подложки; параметры приходят из состояния
/// настроек, изменения видны мгновенно (формат «вкл/выкл + настройки»).
class _GlassPreview extends StatelessWidget {
  const _GlassPreview({
    required this.label,
    required this.enabled,
    required this.sigma,
    required this.noise,
  });

  final String label;
  final bool enabled;
  final double sigma;
  final double noise;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ds.s16, Ds.s4, Ds.s16, Ds.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: Ds.s8),
          ClipRRect(
            borderRadius: BorderRadius.circular(Ds.r16),
            child: SizedBox(
              height: 104,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Пёстрая подложка: контент под стеклом должен быть
                  // различим, чтобы blur и шум читались на предпросмотре.
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          scheme.primaryContainer,
                          scheme.secondaryContainer,
                          scheme.errorContainer,
                        ],
                      ),
                    ),
                    child: IconTheme(
                      data: IconThemeData(color: scheme.onPrimaryContainer),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Icon(Icons.landscape_outlined, size: 36),
                          Icon(Icons.music_note_outlined, size: 36),
                          Icon(Icons.movie_outlined, size: 36),
                          Icon(Icons.description_outlined, size: 36),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: GlassSurface(
                      enabled: enabled,
                      sigma: sigma,
                      noise: noise,
                      padding: const EdgeInsets.symmetric(
                        horizontal: Ds.s16,
                        vertical: Ds.s12,
                      ),
                      child: Text(
                        'Dazed · Аа Ёж 123',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
