// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Рендер примечаний к релизу в диалоге обновления (фидбек 2026-12-10:
/// «некорректное отображение кодировки и русского языка в Changelog»).
///
/// Диагностика: байты update.json корректны (UTF-8, подпись сходится) —
/// «кракозябры» даёт отображение сырого markdown в plain Text: заголовки
/// «### …», буллеты «- …», выделения «**…**» и код «`…`» показывались как
/// текст. [parseReleaseNotes] разбирает упрощённый markdown release notes
/// (заголовки/буллеты/текст + жирные фрагменты) в структуру строк,
/// [ReleaseNotesView] рисует их стилями темы. Порог трудоёмкости —
/// full-markdown пакет не привлекается: примечания генерируются из
/// CHANGELOG и имеют предсказуемую структуру.

enum NoteLineKind { heading, bullet, text }

/// Фрагмент строки: текст + признак жирного (содержимое «**…**»).
class NoteSpan {
  const NoteSpan(this.text, {this.bold = false});

  final String text;
  final bool bold;
}

/// Строка примечаний после разбора.
class NoteLine {
  const NoteLine(this.kind, this.spans);

  final NoteLineKind kind;
  final List<NoteSpan> spans;

  String get plainText => spans.map((s) => s.text).join();
}

/// Разбор упрощённого markdown release notes в список строк.
///
/// Правила: `#{1,6} ` — заголовок; `- ` или `* ` — буллет; пустые строки
/// и лишние разделители пропускаются; `**текст**` — жирный фрагмент;
/// обратные кавычки и лишние «*» убираются. Кириллица сохраняется как есть.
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

/// Разбор строки на фрагменты с выделением «**жирный**»; обратные кавычки
/// кода убираются (содержимое остаётся обычным текстом).
List<NoteSpan> _spans(String input) {
  final cleaned = input.replaceAll('`', '');
  final spans = <NoteSpan>[];
  final re = RegExp(r'\*\*(.+?)\*\*');
  var start = 0;
  for (final m in re.allMatches(cleaned)) {
    if (m.start > start) {
      spans.add(NoteSpan(cleaned.substring(start, m.start)));
    }
    spans.add(NoteSpan(m.group(1)!, bold: true));
    start = m.end;
  }
  if (start < cleaned.length) {
    // Одиночные «*» без пары убираются, чтобы не показывать сырую разметку.
    spans.add(NoteSpan(cleaned.substring(start).replaceAll('*', '')));
  }
  return spans.where((s) => s.text.isNotEmpty).toList();
}

/// Виджет примечаний: заголовки — titleSmall, буллеты — с точкой-маркером,
/// текст — bodyMedium. Длинные примечания скроллятся (обёртка в модалке).
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView({super.key, required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = parseReleaseNotes(notes);
    final children = <Widget>[];
    for (final line in lines) {
      final style = switch (line.kind) {
        NoteLineKind.heading => theme.textTheme.titleSmall,
        NoteLineKind.bullet => theme.textTheme.bodyMedium,
        NoteLineKind.text => theme.textTheme.bodyMedium,
      };
      final text = RichText(
        text: TextSpan(
          style: style,
          children: [
            for (final span in line.spans)
              TextSpan(
                text: span.text,
                style: span.bold
                    ? const TextStyle(fontWeight: FontWeight.w700)
                    : null,
              ),
          ],
        ),
      );
      children.add(
        line.kind == NoteLineKind.bullet
            ? Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•', style: style),
                    const SizedBox(width: 8),
                    Expanded(child: text),
                  ],
                ),
              )
            : Padding(
                padding: EdgeInsets.only(
                  top: line.kind == NoteLineKind.heading ? 8 : 2,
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
}
