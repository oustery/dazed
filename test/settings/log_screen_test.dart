import 'package:dazed/app/app.dart';
import 'package:dazed/core/log/log_service.dart';
import 'package:dazed/features/settings/presentation/log_screen.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.1.13: экран журнала — список, фильтры, копирование, очистка.
void main() {
  late LogService log;
  late SharedPreferences prefs;

  setUp(() async {
    LogService.resetForTests();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    log = LogService.I;
    log.debug(LogCategory.http, 'GET api → 200');
    log.info(LogCategory.provider, 'mail: resolve ok');
    log.error(LogCategory.http, '✗ GET api: network');
  });

  tearDown(() {
    // resetForTests сам вызывает dispose (один раз, без дубля).
    LogService.resetForTests();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          logServiceProvider.overrideWithValue(log),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: const MaterialApp(home: LogScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('показывает все записи, счётчик и подсказку приватности', (
    tester,
  ) async {
    await pumpScreen(tester);
    // Строки содержат префикс времени — ищем по подстроке.
    expect(find.textContaining('GET api → 200'), findsOneWidget);
    expect(find.textContaining('mail: resolve ok'), findsOneWidget);
    expect(find.textContaining('✗ GET api: network'), findsOneWidget);
    // Системная строка статуса: EN-локаль тестов.
    expect(find.textContaining('Entries: 3'), findsOneWidget);
    expect(
      find.textContaining('only through your explicit action'),
      findsOneWidget,
    );
  });

  testWidgets('фильтр по уровню оставляет только ошибки', (tester) async {
    await pumpScreen(tester);
    // Чип уровня E.
    await tester.tap(find.widgetWithText(FilterChip, 'E'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GET api → 200'), findsNothing);
    expect(find.textContaining('mail: resolve ok'), findsNothing);
    expect(find.textContaining('✗ GET api: network'), findsOneWidget);
    // «Все» возвращает полный лог.
    await tester.tap(find.widgetWithText(FilterChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GET api → 200'), findsOneWidget);
  });

  testWidgets('копирование всего кладёт текст в буфер обмена', (tester) async {
    final clipboard = <String, dynamic>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<Object?, Object?>;
          clipboard['text'] = args['text'];
        }
        return null;
      },
    );

    await pumpScreen(tester);
    await tester.tap(find.byIcon(Icons.copy_all_outlined));
    await tester.pumpAndSettle();

    expect(clipboard['text'], isA<String>());
    final text = clipboard['text'] as String;
    expect(text, startsWith('Dazed log —'));
    expect(text, contains('[D][http] GET api → 200'));
    expect(text, contains('[E][http] ✗ GET api: network'));
    expect(find.textContaining('Copied entries: 3'), findsOneWidget);
  });

  testWidgets('тап раскрывает подробность записи', (tester) async {
    log.info(LogCategory.provider, 'with detail', 'stack line 1\nstack line 2');
    await pumpScreen(tester);
    expect(find.textContaining('stack line 1'), findsNothing);
    await tester.tap(find.textContaining('with detail'));
    await tester.pumpAndSettle();
    expect(find.textContaining('stack line 1'), findsOneWidget);
    expect(find.textContaining('stack line 2'), findsOneWidget);
  });

  testWidgets('очистка журнала: диалог подтверждения, буфер и список пусты', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear log').last);
    await tester.pumpAndSettle();
    // Диалог подтверждения: кнопка «Clear log» внутри TextButton.
    await tester.tap(find.widgetWithText(TextButton, 'Clear log'));
    await tester.pumpAndSettle();
    expect(log.entries, isEmpty);
    expect(find.text('Log is empty'), findsOneWidget);
  });

  testWidgets('поиск фильтрует записи по подстроке', (tester) async {
    await pumpScreen(tester);
    await tester.enterText(find.byType(TextField), 'resolve');
    await tester.pumpAndSettle();
    expect(find.textContaining('mail: resolve ok'), findsOneWidget);
    expect(find.textContaining('GET api → 200'), findsNothing);
  });
}
