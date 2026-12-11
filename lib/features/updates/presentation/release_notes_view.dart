// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../design_system/tokens.dart';

/// Рендер примечаний к релизу в диалоге обновления.
///
/// Фидбек 2026-12-10: «некорректное отображение кодировки и русского
/// языка в Changelog» — байты update.json корректны (UTF-8, подпись
/// сходится), «кракозябры» давало отображение сырого markdown в plain
/// Text. [parseReleaseNotes] разбирает упрощённый markdown release notes
/// (заголовки/буллеты/текст + жирные и кодовые фрагменты) в структуру
/// строк, [ReleaseNotesView] рисует их стилями темы.
///
/// Фидбек 2026-12-11: вместо плоской колонки — [ReleaseNotesPanel]:
/// раскрывающееся меню секций (ExpansionTile в стилистике Material 3
/// приложения): первая секция раскрыта, остальные — тапом; версия и
/// размер — бейджами в диалоге (update_flow).
///
/// Full-markdown пакет не привлекается: примечания генерируются из
/// CHANGELOG и имеют предсказуемую структуру.

enum NoteLineKind { heading, bullet, text }

/// Фрагмент строки: текст + признак жирного («**…**») и кода («`…`»).
class NoteSpan {
  const NoteSpan(this.text, {this.bold = false, this.code = false});

  final String text;
  final bool bold;
  final bool code;
}

/// Строка примечаний после разбора.
class NoteLine {
  const NoteLine(this.kind, this.spans);

  final NoteLineKind kind;
  final List<NoteSpan> spans;

  String get plainText => spans.map((s) => s.text).join();
}

/// Секция примечаний: строка-заголовок «### …» и её содержимое.
/// [title] == null — вступительная секция до первого заголовка.
class NoteSection {
  const NoteSection(this.title, this.lines);

  final String? title;
  final List<NoteLine> lines;
}

/// Разбор упрощённого markdown release notes в список строк.
///
/// Правила: `#{1,6} ` — заголовок; `- ` или `* ` — буллет; пустые строки
/// и лишние разделители пропускаются; `**текст**` — жирный фрагмент;
/// `` `текст` `` — кодовый фрагмент. Кириллица сохраняется как есть.
List<NoteLine> parseReleaseNotes(String raw) {
  final lines = <NoteLine>[];
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.startsWith('---') || trimmed.startsWith('===')) continue;
    final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(trimmed);
    if (heading != null) {
      lines.add(NoteLine(NoteLineKind.heading, _spans(heading.group(1)!)));
      continue;
    }
    final bullet = RegExp(r'^[-*]\s+(.*)$').firstMatch(trimmed);
    if (bullet != null) {
      lines.add(NoteLine(NoteLineKind.bullet, _spans(bullet.group(1)!)));
      continue;
    }
    lines.add(NoteLine(NoteLineKind.text, _spans(trimmed)));
  }
  return lines;
}

/// Группировка разобранных строк в секции для [ReleaseNotesPanel]:
/// строка-заголовок открывает новую секцию; строки до первого заголовка —
/// вступительная секция (title == null), рисуется без плитки.
List<NoteSection> groupReleaseNotes(List<NoteLine> lines) {
  final sections = <NoteSection>[];
  String? title;
  var buffer = <NoteLine>[];
  void flush() {
    if (buffer.isNotEmpty || title != null) {
      sections.add(NoteSection(title, buffer));
    }
    title = null;
    buffer = <NoteLine>[];
  }

  for (final line in lines) {
    if (line.kind == NoteLineKind.heading) {
      flush();
      title = line.plainText;
    } else {
      buffer.add(line);
    }
  }
  flush();
  return sections;
}

/// Разбор строки на фрагменты: сперва выделяются кодовые сегменты
/// (обратные кавычки), затем внутри обычного текста — жирные «**…**».
/// Одиночные «*» без пары убираются, чтобы не показывать сырую разметку.
List<NoteSpan> _spans(String input) {
  final spans = <NoteSpan>[];
  final codeRe = RegExp('`([^`]*)`');
  var pos = 0;
  for (final m in codeRe.allMatches(input)) {
    if (m.start > pos) spans.addAll(_boldSpans(input.substring(pos, m.start)));
    spans.add(NoteSpan(m.group(1)!, code: true));
    pos = m.end;
  }
  if (pos < input.length) spans.addAll(_boldSpans(input.substring(pos)));
  return spans.where((s) => s.text.isNotEmpty).toList();
}

/// Жирные фрагменты внутри обычного (некодового) текста.
List<NoteSpan> _boldSpans(String input) {
  final spans = <NoteSpan>[];
  final re = RegExp(r'\*\*(.+?)\*\*');
  var start = 0;
  for (final m in re.allMatches(input)) {
    if (m.start > start) {
      spans.add(NoteSpan(_clean(input.substring(start, m.start))));
    }
    spans.add(NoteSpan(m.group(1)!, bold: true));
    start = m.end;
  }
  if (start < input.length) {
    spans.add(NoteSpan(_clean(input.substring(start))));
  }
  return spans;
}

/// Одиночные «*» без пары убираются (сырая разметка не показывается).
String _clean(String s) => s.replaceAll('*', '');

/// Виджет строки примечаний: заголовки — titleSmall, буллеты — с
/// точкой-маркером, текст — bodyMedium; жирный — w700, код — моно-шрифт
/// [Ds.fontMono] на тонированной подложке.
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView({super.key, required this.notes}) : lines = null;

  /// Готовый список строк (секции панелей) — без повторного разбора.
  const ReleaseNotesView.lines({super.key, required this.lines}) : notes = '';

  final String notes;
  final List<NoteLine>? lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final resolved = lines ?? parseReleaseNotes(notes);
    final children = <Widget>[];
    for (final line in resolved) {
      final style = switch (line.kind) {
        NoteLineKind.heading => theme.textTheme.titleSmall,
        NoteLineKind.bullet => theme.textTheme.bodyMedium,
        NoteLineKind.text => theme.textTheme.bodyMedium,
      };
      final text = Text.rich(
        TextSpan(
          style: style,
          children: [
            for (final span in line.spans) _inlineSpan(context, span, style),
          ],
        ),
      );
      children.add(
        line.kind == NoteLineKind.bullet
            ? Padding(
                padding: const EdgeInsets.only(left: Ds.s12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•', style: style),
                    const SizedBox(width: Ds.s8),
                    Expanded(child: text),
                  ],
                ),
              )
            : Padding(
                padding: EdgeInsets.only(
                  top: line.kind == NoteLineKind.heading ? Ds.s8 : Ds.s4,
                ),
                child: text,
              ),
      );
    }
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  /// Один фрагмент строки: обычный/жирный — TextSpan, код — WidgetSpan
  /// с моно-шрифтом на тонированной подложке (нотация M3 приложения).
  InlineSpan _inlineSpan(BuildContext context, NoteSpan span, TextStyle? base) {
    if (!span.code) {
      return TextSpan(
        text: span.text,
        style: span.bold ? base?.copyWith(fontWeight: FontWeight.w700) : null,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Ds.s4, vertical: Ds.s4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(Ds.r8),
        ),
        child: Text(
          span.text,
          style: (theme.textTheme.bodyMedium ?? base ?? const TextStyle())
              .copyWith(
                fontFamily: Ds.fontMono,
                fontSize: Ds.monoFontSize,
                color: scheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

/// Фидбек 2026-12-11: примечания как раскрывающееся меню секций —
/// ExpansionTile в стилистике Material 3 приложения (токены [Ds],
/// тонированная поверхность surfaceContainerHighest, радиусы спеки).
/// Первая секция раскрыта; состояние каждой плитки сохраняется при
/// сворачивании диалога (PageStorageKey).
class ReleaseNotesPanel extends StatelessWidget {
  const ReleaseNotesPanel({super.key, required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sections = groupReleaseNotes(parseReleaseNotes(notes));
    if (sections.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < sections.length; i++)
          if (sections[i].title == null)
            // Вступительная секция без заголовка — обычный текст.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Ds.s4),
              child: ReleaseNotesView.lines(lines: sections[i].lines),
            )
          else
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : Ds.s8),
              child: Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: PageStorageKey('release-notes-$i'),
                  initiallyExpanded: i == 0,
                  maintainState: true,
                  tilePadding: const EdgeInsets.symmetric(
                    horizontal: Ds.s12,
                    vertical: Ds.s4,
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(
                    Ds.s12,
                    0,
                    Ds.s12,
                    Ds.s8,
                  ),
                  collapsedBackgroundColor: scheme.surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  backgroundColor: scheme.surfaceContainerHighest.withValues(
                    alpha: 0.5,
                  ),
                  collapsedShape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Ds.r12),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Ds.r12),
                  ),
                  collapsedIconColor: scheme.onSurfaceVariant,
                  iconColor: scheme.primary,
                  title: Text(
                    sections[i].title!,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ReleaseNotesView.lines(lines: sections[i].lines),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
