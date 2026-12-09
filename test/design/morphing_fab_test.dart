import 'package:dazed/design_system/morphing_fab.dart';
import 'package:dazed/design_system/theme.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Волна 3 (аудит 6.8): MorphingFab — морф формы и размера на пружине,
/// состояния visible/hidden/loading, динамическая Semantics-метка.
void main() {
  Future<void> pumpFab(
    WidgetTester tester, {
    String? label,
    bool visible = true,
    bool loading = false,
    String? semanticLabel,
    VoidCallback? onPressed,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Center(
            child: MorphingFab(
              onPressed: onPressed ?? () {},
              icon: Icons.add_link_outlined,
              label: label,
              semanticLabel: semanticLabel,
              visible: visible,
              loading: loading,
            ),
          ),
        ),
      ),
    );
    // Пружина морфа успокаивается (два шага достаточно для 300 мс).
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('morphFabWidth (аудит 6.8: minSize 56×56)', () {
    const style = TextStyle(fontSize: 14);

    test('без подписи — свёрнутый FAB 56', () {
      expect(morphFabWidth(null, style), 56);
      expect(morphFabWidth('', style), 56);
    });

    test('с подписью — шире 56 и растёт с длиной текста', () {
      final short = morphFabWidth('OK', style);
      final long = morphFabWidth('Добавить ссылку', style);
      expect(short, greaterThan(56));
      expect(long, greaterThan(short));
    });
  });

  testWidgets('extended FAB: высота 56, ширина шире свёрнутого', (
    tester,
  ) async {
    await pumpFab(tester, label: 'Добавить ссылку');
    final size = tester.getSize(find.byType(MorphingFab));
    expect(size.height, 56);
    expect(size.width, greaterThan(56));
  });

  testWidgets('без подписи — свёрнутый 56×56', (tester) async {
    await pumpFab(tester);
    final size = tester.getSize(find.byType(MorphingFab));
    expect(size.width, 56);
    expect(size.height, 56);
  });

  testWidgets('hidden: исчез из дерева и из семантики', (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    await pumpFab(tester, label: 'Добавить ссылку', visible: false);
    final size = tester.getSize(find.byType(MorphingFab));
    expect(size.height, 0);
    expect(find.bySemanticsLabel('Добавить ссылку'), findsNothing);
    // Handle закрывается до конца теста — проверка фреймворка строгая.
    semanticsHandle.dispose();
  });

  testWidgets('loading: спиннер вместо иконки, нажатие заблокировано', (
    tester,
  ) async {
    var tapped = false;
    await pumpFab(
      tester,
      label: 'Скачать (2)',
      loading: true,
      onPressed: () => tapped = true,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.add_link_outlined), findsNothing);
    await tester.tap(find.byType(MorphingFab));
    expect(tapped, isFalse);
  });

  testWidgets('динамическая Semantics-метка и флаг кнопки', (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    await pumpFab(
      tester,
      label: 'Скачать (2)',
      semanticLabel: 'Скачать выбранные файлы: 2',
    );
    // Динамическая метка озвучивается как кнопка (аудит 6.8). Проверка
    // по свойствам виджета Semantics — без deprecated-флагов dart:ui.
    final semantics = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.label == 'Скачать выбранные файлы: 2')
        .first;
    expect(semantics.properties.button, isTrue);
    semanticsHandle.dispose();
  });

  testWidgets('форма — радиус 16 по спеке CloudBox (extended FAB = md)', (
    tester,
  ) async {
    // Исправление по отзыву: прежде был squircle 20, затем стадион —
    // целевой дизайн (скриншоты CloudBox) задаёт rounded-md 16.
    await pumpFab(tester, label: 'Добавить ссылку');
    final container = tester.widget<Container>(
      find.descendant(
        of: find.byType(MorphingFab),
        matching: find.byType(Container),
      ),
    );
    final shape =
        (container.decoration as ShapeDecoration).shape
            as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(16));
    // И у темы FAB тот же радиус — одинаковая форма везде.
    final theme = Theme.of(tester.element(find.byType(MorphingFab)));
    final themeShape =
        theme.floatingActionButtonTheme.shape as RoundedRectangleBorder;
    expect(themeShape.borderRadius, BorderRadius.circular(16));
  });

  testWidgets('disableAnimations: морф подписи завершается мгновенно', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const _LabelSwapFab(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(MorphingFab)).width, 56);
    await tester.tap(find.byIcon(Icons.swap_horiz_outlined));
    // Один кадр — без pumpAndSettle: пружина должна была быть пропущена,
    // extended-ширина установлена сразу.
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getSize(find.byType(MorphingFab)).width, greaterThan(56));
  });
}

/// Переключатель подписи для a11y-теста: тап разворачивает FAB.
class _LabelSwapFab extends StatefulWidget {
  const _LabelSwapFab();

  @override
  State<_LabelSwapFab> createState() => _LabelSwapFabState();
}

class _LabelSwapFabState extends State<_LabelSwapFab> {
  String? _label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.swap_horiz_outlined),
          onPressed: () => setState(() => _label ??= 'Скачать (2)'),
        ),
        MorphingFab(
          onPressed: () {},
          icon: Icons.download_outlined,
          label: _label,
        ),
      ],
    );
  }
}
