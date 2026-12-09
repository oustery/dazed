import 'package:dazed/app/app.dart';
import 'package:dazed/features/library/presentation/link_field.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Аудит видео (v0.1.19): строка распознавания ссылки с кнопкой
/// «Открыть содержимое» вылетала за правый край на 480 dp — кнопка
/// была обрезана; под пустым полем висела «ошибка валидации» до
/// всякого ввода.
void main() {
  testWidgets('валидная ссылка: бейдж и кнопка в границах экрана', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'app.language': 'ru'});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LinkField())),
      ),
    );

    // Вводим валидную ссылку Облака Mail.ru.
    await tester.enterText(
      find.byType(TextField),
      'https://cloud.mail.ru/public/ckb9/L1P7LGCGo',
    );
    await tester.pump(const Duration(milliseconds: 400)); // дебаунс

    // Бейдж и кнопка появились.
    expect(find.text('Облако Mail.ru'), findsOneWidget);
    final openButton = find.text('Открыть содержимое');
    expect(openButton, findsOneWidget);

    // Баг аудита: кнопка обязана быть внутри экрана (правый край
    // кнопки ≤ ширины экрана).
    final buttonRect = tester.getRect(openButton);
    expect(buttonRect.right, lessThanOrEqualTo(480));
  });

  testWidgets('пустое поле без фокуса: пример-подсказка, НЕ ошибка', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app.language': 'ru'});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LinkField())),
      ),
    );
    await tester.pump();

    // Подсказка-пример вместо преждевременной «ошибки валидации»:
    // поле не выглядит сломанным ещё до ввода (аудит видео).
    expect(
      find.text('Яндекс Диск или Облако Mail.ru — без аккаунта'),
      findsOneWidget,
    );
    expect(find.text('Это не похоже на публичную ссылку облака'), findsNothing);
  });

  testWidgets('мусорный ввод: ошибка в error-цвете, баннера нет', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app.language': 'ru'});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LinkField())),
      ),
    );

    await tester.enterText(find.byType(TextField), 'jfjrjr');
    await tester.pump(const Duration(milliseconds: 400));

    final errorFinder = find.text('Это не похоже на публичную ссылку облака');
    expect(errorFinder, findsOneWidget);
    // Ошибка — в error-цвете схемы (аудит видео: серый на тёмном).
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    final errorText = tester.widget<Text>(errorFinder);
    expect(errorText.style?.color, theme.colorScheme.error);

    // v0.1.21 (макет CloudBox): баннер с кнопкой «Открыть содержимое»
    // показывается только для валидной ссылки — при мусорном вводе его
    // нет вовсе (прежде кнопка висела disabled и выходила за экран).
    expect(find.text('Открыть содержимое'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });
}
