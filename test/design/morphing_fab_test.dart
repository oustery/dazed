import 'package:dazed/design_system/dazed_tokens.dart';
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
    MorphFabShape shape = MorphFabShape.squircle,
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
              shape: shape,
            ),
          ),
        ),
      ),
    );
    // Пружина морфа успокаивается (два шага достаточно для 300 мс).
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
  }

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

  testWidgets('disableAnimations: морф формы завершается мгновенно', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const _ShapeSwapFab(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.swap_horiz_outlined));
    // Один кадр — без pumpAndSettle: пружина должна была быть пропущена.
    await tester.pump(const Duration(milliseconds: 16));
    final container = tester.widget<Container>(
      find.descendant(
        of: find.byType(MorphingFab),
        matching: find.byType(Container),
      ),
    );
    final shape =
        (container.decoration as ShapeDecoration).shape as SquircleBorder;
    expect(shape.radius, 28);
  });
}

/// Переключатель формы для a11y-теста: тап меняет squircle → pill.
class _ShapeSwapFab extends StatefulWidget {
  const _ShapeSwapFab();

  @override
  State<_ShapeSwapFab> createState() => _ShapeSwapFabState();
}

class _ShapeSwapFabState extends State<_ShapeSwapFab> {
  MorphFabShape _shape = MorphFabShape.squircle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.swap_horiz_outlined),
          onPressed: () => setState(
            () => _shape = _shape == MorphFabShape.squircle
                ? MorphFabShape.pill
                : MorphFabShape.squircle,
          ),
        ),
        MorphingFab(
          onPressed: () {},
          icon: Icons.download_outlined,
          label: 'Скачать (2)',
          shape: _shape,
        ),
      ],
    );
  }
}
