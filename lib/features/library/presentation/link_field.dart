import 'dart:async';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/url_guard.dart';
import '../../../design_system/tokens.dart';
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
    // v0.1.32 (исправление): setState после async gap — пользователь мог
    // закрыть экран, пока читался буфер (setState after dispose).
    if (!mounted) return;
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _controller.text = text;
    setState(() {
      _target = providerRegistry.detect(text);
    });
  }

  void _submit() {
    final url = _controller.text.trim();
    // v0.1.32 (исправление): валидация синхронно. Прежде цель бралась из
    // _target, который обновлял только дебаунс 300 мс: Enter в пределах
    // окна дебаунса молча ничего не делал («Enter не работает»).
    if (url.isEmpty || providerRegistry.detect(url) == null) return;
    widget.onSubmit?.call(url);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final hasText = _controller.text.trim().isNotEmpty;
    // Спека CloudBox: URL — моно-шрифт (Spline Sans Mono), бейдж
    // провайдера переносится в баннер под полем (fixes: правый край).
    final monoStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFamily: Ds.fontMono,
      fontSize: Ds.monoFontSize,
      letterSpacing: 0,
    );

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
          style: monoStyle,
          decoration: InputDecoration(
            hintText: s.libLinkHint,
            hintStyle: monoStyle?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            prefixIcon: Icon(
              Icons.link_outlined,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 44),
            isDense: true,
            // Форма поля — из InputDecorationTheme (r16, outlined).
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: s.libLinkPaste,
                  icon: const Icon(Icons.content_paste_outlined, size: 20),
                  onPressed: _paste,
                ),
                if (hasText)
                  IconButton(
                    tooltip: s.selExit,
                    icon: const Icon(Icons.close_outlined, size: 20),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _target = null);
                    },
                  ),
              ],
            ),
          ),
        ),
        // Баннер валидной ссылки (макет CloudBox): провайдер + состояние
        // + пилюля «Открыть содержимое» на всю ширину карточки.
        if (hasText && _target != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(Ds.s12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(Ds.r16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 20,
                      color: _successColor(theme),
                    ),
                    const SizedBox(width: Ds.s8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(switch (_target!.provider) {
                            ProviderId.yandexDisk => s.providerYandex,
                            ProviderId.mailCloud => s.providerMail,
                            ProviderId.mega => s.providerMega,
                          }, style: theme.textTheme.titleSmall),
                          Text(
                            s.libLinkReady,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Ds.s12),
                FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.arrow_forward_outlined, size: 18),
                  label: Text(s.libLinkOpen),
                ),
              ],
            ),
          ),
        ],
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
        if (hasText && _target == null) ...[
          const SizedBox(height: 4),
          Text(
            s.libLinkInvalid,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }

  /// Семантический успех (спека: success #8CD790 в тёмной теме) —
  /// только для «ссылка распознана», не как декор.
  Color _successColor(ThemeData theme) =>
      theme.brightness == Brightness.dark ? Ds.successDark : Ds.successLight;
}
