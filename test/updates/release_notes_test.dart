import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/features/updates/presentation/release_notes_view.dart';

/// Фидбек 2026-12-10: примечания к релизу в модалке обновления.
/// Байты update.json валидны — дефект был в отображении сырого markdown;
/// парсер обязан сохранять кириллицу как есть и убирать разметку.

const sample = '''
### Сеть и данные
- BUG-001 (S2): тело HTTP-ответа декодировалось как Latin-1 —
  каждый байт становился «кракозяброй»
- **Плеер**: панель обновляется (`BUG-004`)

---

### Пагинация
Новая страница не сбрасывает скролл.
''';

void main() {
  test('заголовки и буллеты распознаются, «---» пропускается', () {
    final lines = parseReleaseNotes(sample);
    final kinds = lines.map((l) => l.kind).toList();
    expect(kinds.first, NoteLineKind.heading);
    expect(kinds.where((k) => k == NoteLineKind.heading).length, 2);
    expect(
      kinds.where((k) => k == NoteLineKind.bullet).length,
      2,
      reason: 'буллеты первой группы; вторая группа — обычный текст',
    );
    expect(
      lines.any((l) => l.plainText.contains('---')),
      isFalse,
      reason: 'разделители markdown не показываются',
    );
  });

  test('кириллица сохраняется без искажений (фидбек: кодировка)', () {
    final lines = parseReleaseNotes(sample);
    expect(lines.first.plainText, 'Сеть и данные');
    // Многострочный пункт markdown: продолжение — отдельная строка разбора.
    expect(lines.any((l) => l.plainText.contains('тело HTTP-ответа')), isTrue);
    expect(
      lines.any((l) => l.plainText.contains('«кракозяброй»')),
      isTrue,
      reason: 'кириллица и кавычки-ёлочки не искажаются',
    );
  });

  test('**жирный** выделяется, обратные кавычки убираются', () {
    final lines = parseReleaseNotes(sample);
    final bullet = lines.firstWhere((l) => l.plainText.contains('панель'));
    final bold = bullet.spans.where((s) => s.bold).toList();
    expect(bold.map((s) => s.text), ['Плеер']);
    expect(bullet.plainText, isNot(contains('`')));
    expect(bullet.plainText, isNot(contains('**')));
  });

  test('пустые строки пропускаются, «*»-буллет поддержан', () {
    final lines = parseReleaseNotes('# Заголовок\n\n* пункт\n\nтекст');
    expect(lines.map((l) => l.kind), [
      NoteLineKind.heading,
      NoteLineKind.bullet,
      NoteLineKind.text,
    ]);
    expect(lines[1].plainText, 'пункт');
  });

  test('пустое примечание — пустой список', () {
    expect(parseReleaseNotes('\n  \n'), isEmpty);
  });
}
