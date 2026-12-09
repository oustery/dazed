// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
import 'dart:ui' show lerpDouble;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'dazed_tokens.dart';
import 'tokens.dart';

/// Целевая ширина MorphingFab: без подписи — 56 dp (minSize из аудита),
/// с подписью — отступы 16 + иконка 24 + зазор 8 + ширина текста.
/// Чистая функция: тестируется без виджетов.
double morphFabWidth(
  String? label,
  TextStyle? labelStyle, {
  double textScale = 1.0,
  double iconSize = 24,
  double gap = 8,
  double horizontalPadding = 16,
  double collapsedExtent = Ds.fabExtent,
}) {
  if (label == null || label.isEmpty) return collapsedExtent;
  final painter = TextPainter(
    text: TextSpan(text: label, style: labelStyle),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.linear(textScale),
  )..layout();
  return horizontalPadding * 2 + iconSize + gap + painter.width;
}

/// MorphingFab (раздел 6.8 аудита, волна 3): главное контекстное
/// действие с морфом размера и подписи на пружине 300 мс.
///
/// Форма — радиус 16 по спеке CloudBox (extended FAB = md; прежде был
/// фирменный squircle 20, читавшийся как «неправильное скругление»).
///
/// Состояния: visible/hidden (поиск, пустая библиотека; в мультивыборе
/// панель действий и FAB меняются ролями), loading (внутренний спиннер
/// при старте задачи), disabled (onPressed == null — «ничего не
/// выбрано»). Токены: primaryContainer/onPrimaryContainer, тень level 3.
class MorphingFab extends StatefulWidget {
  const MorphingFab({
    super.key,
    required this.onPressed,
    required this.icon,
    this.label,
    this.semanticLabel,
    this.visible = true,
    this.loading = false,
  });

  final VoidCallback? onPressed;

  final IconData icon;

  /// Подпись (extended). null — свёрнутый FAB 56×56.
  final String? label;

  /// Динамическая Semantics-метка (раздел 6.8: «Скачать выбранные
  /// файлы, 2 файла, 2,6 гигабайта»); по умолчанию — [label].
  final String? semanticLabel;

  final bool visible;
  final bool loading;

  @override
  State<MorphingFab> createState() => _MorphingFabState();
}

class _MorphingFabState extends State<MorphingFab>
    with TickerProviderStateMixin {
  // Морф размера/подписи: 0 — свёрнут, 1 — extended.
  late final AnimationController _morph = AnimationController.unbounded(
    vsync: this,
    value: widget.label == null ? 0 : 1,
  );

  // Присутствие: 0 — скрыт, 1 — виден.
  late final AnimationController _presence = AnimationController.unbounded(
    vsync: this,
    value: widget.visible ? 1 : 0,
  );

  // Ширина подписи для обратного морфа (label может стать null).
  double _labelWidth = 0;

  @override
  void didUpdateWidget(MorphingFab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final animationsOn = !MediaQuery.disableAnimationsOf(context);
    final tokens = DazedTokens.of(context);
    if (oldWidget.label != widget.label) {
      _morph.animateSpring(
        tokens.spring,
        animationsEnabled: animationsOn,
        from: _morph.value,
        to: widget.label == null ? 0 : 1,
      );
    }
    if (oldWidget.visible != widget.visible) {
      _presence.animateSpring(
        tokens.spring,
        animationsEnabled: animationsOn,
        from: _presence.value,
        to: widget.visible ? 1 : 0,
      );
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    _presence.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DazedTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final enabled = widget.onPressed != null && !widget.loading;

    // Фон/контент по состоянию (раздел 6.8): primaryContainer, отключённый
    // — нейтральная поверхность (M3 disabled FAB).
    final background = enabled
        ? scheme.primaryContainer
        : scheme.onSurface.withValues(alpha: 0.12);
    final foreground = enabled
        ? scheme.onPrimaryContainer
        : scheme.onSurface.withValues(alpha: 0.38);

    return Semantics(
      button: true,
      enabled: enabled,
      // Скрытый FAB не объявляется экранного диктора — он не действие.
      excludeSemantics: !widget.visible,
      label: widget.visible ? (widget.semanticLabel ?? widget.label) : null,
      child: AnimatedBuilder(
        animation: Listenable.merge([_morph, _presence]),
        builder: (context, _) {
          final presence = _presence.value.clamp(0.0, 1.0);
          if (presence <= 0) return const SizedBox.shrink();

          final morph = _morph.value.clamp(0.0, 1.0);
          // Спека CloudBox: extended FAB — радиус 16 (md), не стадион
          // (скриншоты отзыва — источник истины).
          final border = RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Ds.r16),
          );
          final width = lerpDouble(
            Ds.fabExtent,
            _extendedWidth(context, labelStyle),
            morph,
          )!;

          return Transform.scale(
            scale: 0.5 + 0.5 * presence,
            child: Opacity(
              opacity: presence,
              child: Transform.translate(
                offset: Offset(0, (1 - presence) * Ds.s16),
                child: IgnorePointer(
                  ignoring: !widget.visible,
                  child: Container(
                    width: width,
                    height: Ds.fabExtent,
                    clipBehavior: Clip.antiAlias,
                    decoration: ShapeDecoration(
                      color: background,
                      shape: border,
                      shadows: [
                        // M3 elevation level 3.
                        BoxShadow(
                          color: scheme.shadow.withValues(alpha: 0.20),
                          offset: const Offset(0, 6),
                          blurRadius: 10,
                        ),
                        BoxShadow(
                          color: scheme.shadow.withValues(alpha: 0.14),
                          offset: const Offset(0, 1),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: border,
                        onTap: enabled ? widget.onPressed : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Ds.s16,
                          ),
                          child: Row(
                            children: [
                              AnimatedSwitcher(
                                duration: tokens.motionFast,
                                child: widget.loading
                                    ? SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor: AlwaysStoppedAnimation(
                                            foreground,
                                          ),
                                        ),
                                      )
                                    : Icon(
                                        widget.icon,
                                        size: 24,
                                        color: foreground,
                                      ),
                              ),
                              // Подпись выезжает с fade+scale: ширина
                              // блока анимируется, текст обрезается по ней.
                              ClipRect(
                                child: SizedBox(
                                  width: _labelWidth * morph,
                                  child: Opacity(
                                    opacity: morph.clamp(0.0, 1.0),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Transform.scale(
                                        scale: 0.7 + 0.3 * morph,
                                        child: Text(
                                          widget.label ?? '',
                                          maxLines: 1,
                                          overflow: TextOverflow.clip,
                                          style: labelStyle?.copyWith(
                                            color: foreground,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Фактическая ширина подписи (и зазора) для анимации ширины блока.
  double _labelExtent(TextStyle? labelStyle) {
    final label = widget.label;
    if (label == null || label.isEmpty) return 0;
    return morphFabWidth(label, labelStyle) - Ds.s16 * 2 - 24;
  }

  double _extendedWidth(BuildContext context, TextStyle? labelStyle) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    if (widget.label == null || widget.label!.isEmpty) return Ds.fabExtent;
    _labelWidth = _labelExtent(labelStyle) * textScale;
    return morphFabWidth(widget.label, labelStyle, textScale: textScale);
  }
}
