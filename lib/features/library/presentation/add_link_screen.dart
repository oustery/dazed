// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
import 'dart:convert';
import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../../core/log/log_service.dart';
import '../../../core/security/url_guard.dart';
import '../../../design_system/components.dart';
import '../../../l10n/strings.dart';
import '../../../providers/registry.dart';
import '../../settings/application/settings_controller.dart';
import '../../diagnostics/network_diagnostics.dart';
import '../application/bulk_import_controller.dart';
import '../application/intent_receiver.dart';
import '../application/library_controller.dart';

/// Экран «Добавление»: вставка URL, распознавание провайдера, понятные
/// ошибки, необязательные имя и заметка; проверка не блокирует интерфейс.
class AddLinkScreen extends ConsumerStatefulWidget {
  const AddLinkScreen({super.key, this.initialUrl});

  final String? initialUrl;

  @override
  ConsumerState<AddLinkScreen> createState() => _AddLinkScreenState();
}

class _AddLinkScreenState extends ConsumerState<AddLinkScreen> {
  late final TextEditingController _url;
  final _name = TextEditingController();
  final _note = TextEditingController();
  bool _checking = false;

  // Фидбек п.4: прогресс массового импорта (зеркало состояния контроллера).
  bool _bulkRunning = false;
  int _bulkChecked = 0;
  int _bulkTotal = 0;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: widget.initialUrl ?? '');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Ссылка из Share intent могла прийти уже после открытия экрана.
      if (!mounted) return;
      final incoming = ref.read(incomingLinkProvider);
      if ((incoming != null && incoming.isNotEmpty) && _url.text.isEmpty) {
        // v0.1.32 (исправление): setState — бейдж провайдера строится в
        // build() из _url.text; смена контроллера без setState не
        // перестраивала State, бейдж «Яндекс Диск / папка» не появлялся,
        // пока пользователь не вводил ещё символ.
        setState(() => _url.text = incoming);
        ref.read(incomingLinkProvider.notifier).consume();
      }
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final target = _url.text.trim().isEmpty
        ? null
        : providerRegistry.detect(_url.text.trim());
    // Фидбек п.4: прогресс конвейера импорта; завершение — сводка диалогом.
    ref.listen<BulkImportState>(bulkImportControllerProvider, (prev, next) {
      setState(() {
        _bulkRunning = next.running;
        _bulkChecked = next.checked;
        _bulkTotal = next.total;
      });
      if (prev?.running == true && !next.running) {
        _showBulkSummary(next);
      }
    });
    ref.listen<String?>(incomingLinkProvider, (prev, next) {
      if (next != null && next.isNotEmpty) {
        // v0.1.32 (исправление): setState — бейдж провайдера не
        // перестраивался без пересборки State (см. initState).
        setState(() => _url.text = next);
        ref.read(incomingLinkProvider.notifier).consume();
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(s.addTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            maxLines: 2,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: s.addUrlHint,
              prefixIcon: const Icon(Icons.link_outlined),
              // Вставка + очистка: значок очистки появляется по мере ввода.
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: s.pasteTooltip,
                    icon: const Icon(Icons.content_paste_outlined),
                    onPressed: _pasteFromClipboard,
                  ),
                  if (_url.text.isNotEmpty)
                    IconButton(
                      tooltip: s.clearSearchTooltip,
                      icon: const Icon(Icons.close_outlined),
                      onPressed: () {
                        _url.clear();
                        setState(() {});
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _ProviderStatus(target: target, text: _url.text, s: s),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: InputDecoration(hintText: s.addNameHint),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 3,
            decoration: InputDecoration(hintText: s.addNoteHint),
          ),
          const SizedBox(height: 24),
          if (_checking)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(minHeight: 3),
            ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _checking ? null : _submit,
              icon: const Icon(Icons.add_link_outlined),
              label: Text(s.addButton),
            ),
          ),
          const SizedBox(height: 12),
          // Фидбек 2026-12-10 (п.4): массовый импорт — выбор текстового
          // файла, Regex-экстракция в изоляте, ограниченно-параллельная
          // проверка и добавление. Валидация та же, что у ручного ввода.
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _bulkRunning ? null : _pickBulkFile,
              icon: const Icon(Icons.file_open_outlined),
              label: Text(s.bulkImportTitle),
            ),
          ),
          if (_bulkRunning) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _bulkTotal > 0 ? _bulkChecked / _bulkTotal : null,
              minHeight: 3,
            ),
            const SizedBox(height: 4),
            Text(
              s.bulkChecking
                  .replaceAll('{x}', '$_bulkChecked')
                  .replaceAll('{y}', '$_bulkTotal'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 12),
          Text(
            s.privacyNote,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    // v0.1.32 (исправление): экран мог закрыться, пока читался буфер.
    if (!mounted) return;
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty) {
      // Автоматическое чтение буфера НЕ выполняется — только по явному нажатию
      // (раздел 3 плана: никакого автоматического чтения буфера обмена).
      setState(() => _url.text = text);
    }
  }

  /// Фидбек п.4: выбор текстового файла со ссылками и запуск конвейера.
  /// Разбор — локальный (приватность); наружу уходят только сами ссылки.
  Future<void> _pickBulkFile() async {
    final s = ref.read(stringsProvider);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'md', 'csv', 'json', 'log'],
      );
      final picked = files.firstOrNull;
      if (picked == null) return;
      final path = picked.path;
      if (path == null) {
        _showBulkError(s.bulkFileReadFailed);
        return;
      }
      final f = File(path);
      if (f.lengthSync() > 10 * 1024 * 1024) {
        _showBulkError(s.bulkFileTooBig);
        return;
      }
      final text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
      await ref.read(bulkImportControllerProvider.notifier).runFromText(text);
    } on PlatformException {
      _showBulkError(s.bulkFileReadFailed);
    } catch (e) {
      // v0.1.32 (исправление): отмена выбора приходит как null/пустой
      // список, а не исключение — под «отмену» здесь попадали РЕАЛЬНЫЕ
      // сбои (нет файлового менеджера, IOException при чтении), и тап
      // «Массовый импорт» молча ничего не делал. Ошибка показывается
      // и логируется.
      LogService.I.warn(
        LogCategory.library,
        'bulk: выбор файла не удался — ${e.runtimeType}',
      );
      _showBulkError(s.bulkFileReadFailed);
    }
  }

  void _showBulkError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Сводка конвейера: счётчики по статусам и первые строки списка.
  Future<void> _showBulkSummary(BulkImportState state) async {
    if (!mounted) return;
    final s = ref.read(stringsProvider);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.bulkImportTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.bulkSummary
                  .replaceAll('{added}', '${state.added}')
                  .replaceAll('{duplicates}', '${state.duplicates}')
                  .replaceAll('{unknown}', '${state.unknown}')
                  .replaceAll('{errors}', '${state.errors}'),
            ),
            if (state.results.isNotEmpty) const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final r in state.results.take(50))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Icon(_bulkStatusIcon(r.status), size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                r.url,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (state.results.length > 50)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          s.bulkTruncated.replaceAll(
                            '{n}',
                            '${state.results.length - 50}',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.cancel),
          ),
        ],
      ),
    );
    ref.read(bulkImportControllerProvider.notifier).reset();
    if (mounted) {
      setState(() {
        _bulkRunning = false;
        _bulkChecked = 0;
        _bulkTotal = 0;
      });
    }
  }

  IconData _bulkStatusIcon(BulkStatus status) => switch (status) {
    BulkStatus.added => Icons.check_circle_outline,
    BulkStatus.duplicate => Icons.copy_outlined,
    BulkStatus.unknown => Icons.help_outline,
    BulkStatus.error => Icons.error_outline,
  };

  Future<void> _submit({bool allowDuplicate = false}) async {
    final s = ref.read(stringsProvider);
    setState(() => _checking = true);
    final result = await ref
        .read(libraryControllerProvider.notifier)
        .add(
          rawUrl: _url.text,
          title: _name.text,
          note: _note.text,
          allowDuplicate: allowDuplicate,
        );
    if (!mounted) return;
    setState(() => _checking = false);

    switch (result) {
      case AddOk(:final source):
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(s.addSuccess)));
          // Фидбек 2026-12-10 (п.1): go() подменял весь стек маршрутов —
          // папка становилась корнем без кнопки «Назад» (приходилось
          // закрывать приложение). pushReplacement кладёт папку НА МЕСТО
          // формы добавления: библиотека остаётся под ней, «Назад»
          // возвращает в библиотеку.
          context.pushReplacement('/folder/${source.id}');
        }
      case AddDuplicate(:final existing):
        final proceed = await _confirmDuplicate(existing.title, s);
        if (proceed == true) {
          await _submit(allowDuplicate: true);
        }
      case AddInvalid():
        _showError(context, s.errInvalidLinkTitle, s.errInvalidLinkBody);
      case AddError(:final code, :final detail):
        final (title, body) = _errorMessage(code, s);
        _showError(
          context,
          title,
          body,
          errorCode: code,
          detail: detail,
          url: _url.text.trim(),
        );
    }
  }

  Future<bool?> _confirmDuplicate(String title, Strings s) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.addExistsTitle),
        content: Text('${s.addExistsBody}\n\n«$title»'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s.addAnyway),
          ),
        ],
      ),
    );
  }

  void _showError(
    BuildContext context,
    String title,
    String body, {
    String? errorCode,
    String? detail,
    String url = '',
  }) {
    final s = ref.read(stringsProvider);
    showDialog<void>(
      context: context,
      builder: (context) {
        // v0.1.16: приватная ссылка и ссылка с паролем — обе решаются
        // у провайдера: честный выход вместо тупика.
        final offerOpen =
            errorCode == 'passwordRequired' || errorCode == 'accessDenied';
        return AlertDialog(
          icon: Icon(errorIconByCode(errorCode ?? 'generic')),
          title: Text(title),
          content: Text(body),
          actions: [
            if (offerOpen)
              TextButton(
                onPressed: () async {
                  final uri = Uri.tryParse(url);
                  if (uri != null && await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: Text(s.openProviderPage),
              ),
            // v0.1.9: повтор из диалога — не нужно закрывать и нажимать
            // кнопку добавления заново.
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _submit();
              },
              child: Text(s.retry),
            ),
            // Диагностика полезна при любом отказе, не только сетевом:
            // для parsing-ошибок видна обезличенная деталь исключения.
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                showNetworkDiagnostics(
                  context,
                  ref,
                  lastError: detail == null || detail.isEmpty
                      ? errorCode
                      : '$errorCode: $detail',
                );
              },
              child: Text(s.diagAction),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.close),
            ),
          ],
        );
      },
    );
  }

  (String, String) _errorMessage(String code, Strings s) =>
      errorMessageByCode(code, s);
}

class _ProviderStatus extends StatelessWidget {
  const _ProviderStatus({
    required this.target,
    required this.text,
    required this.s,
  });

  final LinkTarget? target;
  final String text;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (text.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    if (target == null) {
      return Row(
        children: [
          Icon(Icons.help_outline, size: 16, color: theme.colorScheme.outline),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.errInvalidLinkBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        ],
      );
    }
    final label = switch (target!.provider) {
      ProviderId.yandexDisk => s.providerYandex,
      ProviderId.mailCloud => s.providerMail,
      ProviderId.mega => s.providerMega,
    };
    final kindLabel = target!.kind == LinkKind.file ? s.fileKind : s.folderName;
    return Row(
      children: [
        TagChip(label: label, icon: Icons.check_circle_outline),
        const SizedBox(width: 8),
        Text(kindLabel, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
