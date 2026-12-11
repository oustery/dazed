// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/features/updates/presentation/release_notes_view.dart';

/// Фидбек 2026-12-11: примечания к релизу — раскрывающееся меню секций
/// (ExpansionTile в стилистике M3 приложения): первая секция раскрыта,
/// остальные открываются тапом, содержимое не построено до раскрытия.

const sample = '''
### Сеть и данные
- BUG-001: тело ответа декодировалось как Latin-1 (`BUG-001`)
### Пагинация
Новая страница не сбрасывает скролл.
''';

void main() {
  testWidgets('первая секция раскрыта, вторая раскрывается тапом', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ReleaseNotesPanel(notes: sample)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Заголовки обеих плиток всегда видны; содержимое первой раскрыто
    // (текст и кодовый фрагмент в моно-подложке).
    expect(find.text('Сеть и данные'), findsOneWidget);
    expect(find.text('Пагинация'), findsOneWidget);
    expect(find.textContaining('BUG-001'), findsWidgets);

    // Содержимое второй плитки не построено до раскрытия.
    expect(find.text('Новая страница не сбрасывает скролл.'), findsNothing);

    await tester.tap(find.text('Пагинация'));
    await tester.pumpAndSettle();
    expect(
      find.text('Новая страница не сбрасывает скролл.'),
      findsOneWidget,
      reason: 'тап по заголовку раскрывает секцию',
    );
  });
}
