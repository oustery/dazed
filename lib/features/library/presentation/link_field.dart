import 'dart:async';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../../core/security/url_guard.dart';
import '../../../providers/registry.dart';
import '../../settings/application/settings_controller.dart';

/// Поле приёма публичной ссылки (v0.1.16, волна 1 аудита).
///
/// Спецификация (раздел 6.1 отчёта): floating hint, чип «Вставить из
/// буфера» (чтение буфера — ТОЛЬКО по явному нажатию, раздел 3 плана),
/// дебаунс-валидация 300 мс через providerRegistry.detect, бейдж
/// провайдера, кнопка-глагол «Открыть содержимое», состояния default /
/// focused / valid / invalid / disabled. Используется на главном экране;
/// на экране добавления остаётся расширенная форма.
class LinkField extends ConsumerStatefulWidget {
  const LinkField({super.key, this.onSubmit});

  /// Вызывается с валидной ссылкой (кнопка-глагол или Enter).
  final ValueChanged<String>? onSubmit;

  @override
  ConsumerState<LinkField> createState() => _LinkFieldState();
}

class _LinkFieldState extends ConsumerState<LinkField> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;

  /// Результат последней валидации (после дебаунса).
  LinkTarget? _target;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
    // Начальное значение (например, из Share intent) валидируем сразу.
    if (_controller.text.trim().isNotEmpty) {
      _target = providerRegistry.detect(_controller.text.trim());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  void _onChanged(String value) {
    // Дебаунс 300 мс: бейдж и кнопка не мигают при наборе (волна 1).
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _target = providerRegistry.detect(_controller.text.trim());
      });
    });
  }

  Future<void> _paste() async {
    // Явное действие пользователя — автоматическое чтение буфера
    // запрещено (раздел 3 плана, приватность).
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _controller.text = text;
    setState(() {
      _target = providerRegistry.detect(text);
    });
  }

  void _submit() {
    final url = _controller.text.trim();
    if (url.isEmpty || _target == null) return;
    widget.onSubmit?.call(url);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final hasText = _controller.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focus,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          maxLines: 1,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _submit(),
          onChanged: _onChanged,
          decoration: InputDecoration(
            hintText: s.libLinkHint,
            prefixIcon: const Icon(Icons.link_outlined),
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Ds.r24),
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: s.libLinkPaste,
                  icon: const Icon(Icons.content_paste_outlined),
                  onPressed: _paste,
                ),
                if (hasText)
                  IconButton(
                    tooltip: s.selExit,
                    icon: const Icon(Icons.close_outlined),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _target = null);
                    },
                  ),
              ],
            ),
          ),
        ),
        // Подсказка-пример в пустом поле (аудит видео: прежде тут висела
        // «ошибка валидации» без ввода — поле выглядело сломанным).
        if (!hasText && !_focus.hasFocus) ...[
          const SizedBox(height: 4),
          Text(
            s.libLinkExample,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (hasText) ...[
          const SizedBox(height: 8),
          // Wrap вместо Row (баг по видео): строка с провайдером и
          // кнопкой «Открыть содержимое» не помещалась в ширину экрана
          // на 480 dp — кнопка вылетала за правый край. Wrap переносит
          // кнопку на вторую строку, spacing — вместо рукописных
          // SizedBox'ов.
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_target != null) ...[
                Icon(
                  Icons.check_circle_outline,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                Text(switch (_target!.provider) {
                  ProviderId.yandexDisk => s.providerYandex,
                  ProviderId.mailCloud => s.providerMail,
                }, style: theme.textTheme.labelLarge),
                Text(
                  _target!.kind == LinkKind.file ? s.fileKind : s.folderName,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else
                Text(
                  s.libLinkInvalid,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              FilledButton.icon(
                icon: const Icon(Icons.arrow_forward_outlined, size: 18),
                label: Text(s.libLinkOpen),
                onPressed: _target != null ? _submit : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
