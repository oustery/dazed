// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:dazed/design_system/components.dart';
import 'package:dazed/design_system/theme.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v0.1.22 (макет CloudBox): стадион-сегменты и переключатель настроек —
/// визуальная семантика выборов и тапы.
void main() {
  Widget host(Widget child) => MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('DazedSegmented: выбранный сегмент с галочкой и тапом', (
    tester,
  ) async {
    var changed = 'a';
    await tester.pumpWidget(
      host(
        DazedSegmented<String>(
          segments: const [
            DazedSegment('a', 'Авто'),
            DazedSegment('b', 'Светлая', icon: Icons.light_mode_outlined),
            DazedSegment('c', 'Тёмная', icon: Icons.dark_mode_outlined),
          ],
          selected: 'a',
          onChanged: (v) => changed = v,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Выбранный сегмент — галочка + подпись; невыбранный — только подпись
    // (галочка только одна).
    expect(find.byIcon(Icons.check_outlined), findsOneWidget);
    expect(find.text('Авто'), findsOneWidget);
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);

    // Тап по невыбранному сегменту меняет значение.
    await tester.tap(find.text('Тёмная'));
    await tester.pump();
    expect(changed, 'c');
  });

  testWidgets('DazedSegmented: 4 сегмента DNS — все подписи видны', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 400,
          child: DazedSegmented<String>(
            segments: const [
              DazedSegment('off', 'Выкл'),
              DazedSegment('cf', 'Cloudflare'),
              DazedSegment('g', 'Google'),
              DazedSegment('custom', 'Свой'),
            ],
            selected: 'g',
            onChanged: (_) {},
            minHeight: 38,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Выкл', 'Cloudflare', 'Google', 'Свой']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('DazedSwitch: тап переключает и даёт Semantics checked', (
    tester,
  ) async {
    var value = false;
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) => DazedSwitch(
            value: value,
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Semantics findSwitch() => tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.checked != null)
        .first;
    expect(findSwitch().properties.checked, isFalse);

    await tester.tap(find.byType(DazedSwitch));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(findSwitch().properties.checked, isTrue);

    // Включённое состояние — палец 24 с галочкой цвета primary.
    expect(find.byIcon(Icons.check), findsOneWidget);
  });
}
