import 'package:dazed/app/app.dart';
import 'package:dazed/features/onboarding/presentation/onboarding_screen.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.1.16: онбординг — три страницы сценария «ссылка → содержимое →
/// скачивание»; «Далее» листает, «Пропустить» и «Начать» ставят флаг
/// завершения в SharedPreferences.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> makeContainer() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app.language': 'ru',
    });
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    // Экран завершается context.go('/') — нужен настоящий GoRouter.
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (context, state) => const OnboardingScreen(),
        ),
        GoRoute(path: '/', builder: (context, state) => const Scaffold()),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('страница 1 → «Далее» → страница 2 → «Начать» ставит флаг', (
    tester,
  ) async {
    final container = await makeContainer();
    final prefs = container.read(sharedPreferencesProvider);
    await pumpScreen(tester, container);

    expect(find.text('Вставьте ссылку'), findsOneWidget);
    expect(find.text('Далее'), findsOneWidget);
    expect(prefs.getBool('onboarding.done') ?? false, isFalse);

    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Смотрите содержимое'), findsOneWidget);

    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Скачивайте'), findsOneWidget);
    expect(find.text('Начать'), findsOneWidget);

    await tester.tap(find.text('Начать'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('onboarding.done') ?? false, isTrue);
  });

  testWidgets('«Пропустить» сразу ставит флаг завершения', (tester) async {
    final container = await makeContainer();
    final prefs = container.read(sharedPreferencesProvider);
    await pumpScreen(tester, container);

    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('onboarding.done') ?? false, isTrue);
  });

  testWidgets('после флага последняя страница показывает «Начать»', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app.language': 'ru',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    await pumpScreen(tester, container);

    // Три тапа «Далее» → «Начать» на последней.
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Начать'), findsOneWidget);
  });
}
