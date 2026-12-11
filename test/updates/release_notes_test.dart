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

  test('код в обратных кавычках — отдельный span с флагом code', () {
    final lines = parseReleaseNotes('- панель обновляется (`BUG-004`)');
    final bullet = lines.single;
    expect(bullet.kind, NoteLineKind.bullet);
    final code = bullet.spans.where((s) => s.code).toList();
    expect(code.map((s) => s.text), ['BUG-004']);
    // Жирный флаг не задет, кавычки в plainText не попадают.
    expect(bullet.plainText, contains('BUG-004'));
    expect(bullet.plainText, isNot(contains('`')));
    // Обычный текст вокруг кода сохранён.
    expect(bullet.spans.first.text, contains('панель обновляется ('));
  });

  test('жирный и код в одной строке чередуются по порядку', () {
    final lines = parseReleaseNotes('**Плеер** и `код` и текст');
    final spans = lines.single.spans;
    expect(spans.map((s) => (s.bold, s.code)), [
      (true, false), // Плеер
      (false, false), // ' и '
      (false, true), // код
      (false, false), // ' и текст'
    ]);
  });

  _groupTests();
}

/// Фидбек 2026-12-11: примечания группируются в секции для
/// [ReleaseNotesPanel] — раскрывающееся меню в диалоге обновления.
void _groupTests() {
  test('заголовки открывают секции, вступление — секция без заголовка', () {
    final raw = '''
Вводный абзац.
### Сеть
- пункт 1
- пункт 2
### Пагинация
текст без буллетов
''';
    final sections = groupReleaseNotes(parseReleaseNotes(raw));
    expect(sections.length, 3);
    expect(sections[0].title, isNull, reason: 'вступление до первого ###');
    expect(sections[0].lines.length, 1);
    expect(sections[1].title, 'Сеть');
    expect(sections[1].lines.length, 2);
    expect(sections[2].title, 'Пагинация');
    expect(sections[2].lines.single.plainText, 'текст без буллетов');
  });

  test('заголовок без содержимого сохраняет пустую секцию', () {
    final sections = groupReleaseNotes(parseReleaseNotes('### А\n### Б'));
    expect(sections.length, 2);
    expect(sections[0].title, 'А');
    expect(sections[0].lines, isEmpty);
    expect(sections[1].title, 'Б');
  });

  test('пустой список строк — без секций', () {
    expect(groupReleaseNotes(const []), isEmpty);
  });
}
