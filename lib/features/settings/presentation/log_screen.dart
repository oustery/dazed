// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../library/data/library_transfer.dart';
import '../application/settings_controller.dart' show stringsProvider;

/// Провайдер журнала: глобальный синглтон, переопределяемый в тестах.
final logServiceProvider = Provider<LogService>((ref) => LogService.I);

/// Экран «Журнал приложения»: полный лог с фильтрами, поиском,
/// копированием всего и экспортом в файл (v0.1.13).
class LogScreen extends ConsumerStatefulWidget {
  const LogScreen({super.key});

  @override
  ConsumerState<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends ConsumerState<LogScreen> {
  final _scroll = ScrollController();
  final _searchController = TextEditingController();

  /// Фильтр уровней: пустое множество = показывать всё (включая debug).
  Set<LogLevel> _levels = {};
  String _query = '';

  /// Раскрытые подробности (seq записей).
  final Set<int> _expanded = {};

  /// Автопрокрутка к низу, пока пользователь у конца списка.
  bool _followTail = true;

  /// Сколько записей уже увидел пользователь (для счётчика «новых»).
  int _lastSeenTotal = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _lastSeenTotal = LogService.I.entries.length;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    final nearBottom = _scroll.offset >= max - 80;
    if (nearBottom != _followTail) {
      setState(() => _followTail = nearBottom);
      if (nearBottom) {
        _lastSeenTotal = ref.read(logServiceProvider).entries.length;
      }
    }
  }

  Future<void> _copyAll() async {
    final log = ref.read(logServiceProvider);
    final s = ref.read(stringsProvider);
    await Clipboard.setData(ClipboardData(text: log.exportText()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(s.logCopied.replaceAll('{n}', '${log.entries.length}')),
      ),
    );
  }

  /// Экспорт: полный текст журнала через системный «Сохранить в…» —
  /// тот же контракт, что экспорт библиотеки (R-24). Журнал покидает
  /// устройство только в файл, выбранный пользователем.
  Future<void> _export() async {
    final log = ref.read(logServiceProvider);
    final s = ref.read(stringsProvider);
    final messenger = ScaffoldMessenger.of(context);
    final saved = await ref
        .read(libraryFilePortProvider)
        .saveExport(fileName: 'dazed-log.txt', content: log.exportText());
    if (!saved) return;
    messenger.showSnackBar(SnackBar(content: Text(s.logExportSaved)));
  }

  Future<void> _clear() async {
    final s = ref.read(stringsProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.logClearTitle),
        content: Text(s.logClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s.logClear),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(logServiceProvider).clear();
      if (!mounted) return;
      _lastSeenTotal = 0;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.logCleared)));
    }
  }

  Future<void> _copyEntry(LogEntry e) async {
    await Clipboard.setData(ClipboardData(text: e.formatFull()));
    if (!mounted) return;
    final s = ref.read(stringsProvider);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.logCopied.replaceAll('{n}', '1'))));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final log = ref.watch(logServiceProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.logTitle),
        actions: [
          IconButton(
            tooltip: s.logCopyAll,
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: _copyAll,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'export') _export();
              if (v == 'clear') _clear();
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 'export', child: Text(s.logExport)),
              PopupMenuItem(value: 'clear', child: Text(s.logClear)),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Ds.s16, 0, Ds.s16, Ds.s12),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: s.logSearchHint,
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: log,
        builder: (context, _) {
          final entries = log.where(levels: _levels, query: _query);
          if (_followTail) {
            // Держим хвост списка видимым: новые записи уходят вниз,
            // пользователь видит свежий лог без прокрутки.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_scroll.hasClients) return;
              _scroll.jumpTo(_scroll.position.maxScrollExtent);
              _lastSeenTotal = log.entries.length;
            });
          }
          return Column(
            children: [
              _FilterBar(
                s: s,
                selected: _levels,
                onChanged: (set) => setState(() => _levels = set),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Ds.s16,
                  vertical: Ds.s4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _statusLine(s, log),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(child: Text(s.logEmpty))
                    : ListView.builder(
                        controller: _scroll,
                        itemCount: entries.length,
                        itemBuilder: (context, i) {
                          final e = entries[i];
                          return _EntryTile(
                            entry: e,
                            expanded: _expanded.contains(e.seq),
                            onTap: () => setState(() {
                              if (!_expanded.remove(e.seq)) {
                                _expanded.add(e.seq);
                              }
                            }),
                            onCopy: () => _copyEntry(e),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(Ds.s12),
                child: Text(
                  s.logPrivacyNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: _followTail
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                setState(() => _followTail = true);
                _lastSeenTotal = ref.read(logServiceProvider).entries.length;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scroll.hasClients) {
                    _scroll.jumpTo(_scroll.position.maxScrollExtent);
                  }
                });
              },
              icon: const Icon(Icons.arrow_downward),
              label: Text(
                s.logNewEntries.replaceAll(
                  '{n}',
                  '${(log.entries.length - _lastSeenTotal).clamp(0, 9999)}',
                ),
              ),
            ),
    );
  }

  String _statusLine(Strings s, LogService log) {
    var line = s.logEntryCount.replaceAll('{n}', '${log.entries.length}');
    if (log.isTruncated) {
      line += ' · ${s.logTruncated.replaceAll('{n}', '${log.dropped}')}';
    }
    if (!log.fileOk) {
      line += ' · ${s.logFileUnavailable}';
    }
    return line;
  }
}

/// Панель фильтра уровней: чипы; «Все» сбрасывает фильтр (полный лог).
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.s,
    required this.selected,
    required this.onChanged,
  });

  final Strings s;
  final Set<LogLevel> selected;
  final ValueChanged<Set<LogLevel>> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Ds.s16),
      child: Row(
        children: [
          FilterChip(
            label: Text(s.logFilterAll),
            selected: selected.isEmpty,
            onSelected: (_) => onChanged({}),
          ),
          const SizedBox(width: Ds.s8),
          for (final level in LogLevel.values) ...[
            // Аудит видео: одно-буквенные чипы D/I/W/E без расшифровки
            // непонятны — tooltip объясняет уровень каждой букве.
            Tooltip(
              message: levelTooltip(level, s),
              child: FilterChip(
                label: Text(level.label),
                selected: selected.contains(level),
                onSelected: (on) {
                  final set = {...selected};
                  if (on) {
                    set.add(level);
                  } else {
                    set.remove(level);
                  }
                  onChanged(set);
                },
              ),
            ),
            const SizedBox(width: Ds.s8),
          ],
        ],
      ),
    );
  }
}

/// Расшифровка уровня журнала для tooltip чипа фильтра.
String levelTooltip(LogLevel level, Strings s) => switch (level) {
  LogLevel.debug => s.logLevelDebug,
  LogLevel.info => s.logLevelInfo,
  LogLevel.warning => s.logLevelWarn,
  LogLevel.error => s.logLevelError,
};

/// Строка журнала: моно-шрифт, цвет по уровню, тап — подробность,
/// долгий тап — копирование записи.
class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.expanded,
    required this.onTap,
    required this.onCopy,
  });

  final LogEntry entry;
  final bool expanded;
  final VoidCallback onTap;
  final VoidCallback onCopy;

  Color _color(ColorScheme scheme) => switch (entry.level) {
    LogLevel.debug => scheme.outline,
    LogLevel.info => scheme.onSurface,
    LogLevel.warning => scheme.tertiary,
    LogLevel.error => scheme.error,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _color(theme.colorScheme);
    final detail = entry.detail;
    return InkWell(
      onTap: onTap,
      onLongPress: onCopy,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Ds.s16,
          vertical: Ds.s4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.formatLine(),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: color,
              ),
            ),
            if (expanded && detail != null && detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Ds.s4),
                child: SelectableText(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
