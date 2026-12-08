import 'package:dazed/app/app.dart';
import 'package:dazed/core/log/log_service.dart';
import 'package:dazed/features/diagnostics/network_diagnostics.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.1.14: регресс-тест краша «Cannot modify an unmodifiable list» —
/// результаты _results присваивались в const-список (полевой лог v0.1.13
/// #44–#46: три uncaught-краша на каждое открытие диалога диагностики),
/// построчный прогресс не работал с v0.1.9.
void main() {
  setUp(() {
    LogService.resetForTests();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(LogService.resetForTests);

  Future<SharedPreferences> mockPrefs() => SharedPreferences.getInstance();

  HostCheckResult okResult(String label) => HostCheckResult(
    label: label,
    ok: true,
    detail: 'HTTPS 200',
    ms: 12,
    ips: '93.184.216.34',
  );

  testWidgets('построчный прогресс: результаты подставляются без краша', (
    tester,
  ) async {
    final prefs = await mockPrefs();
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: NetworkDiagnosticsDialog(
                checker: (label, host, {s}) async {
                  calls++;
                  return okResult(label);
                },
              ),
            ),
          ),
        ),
      ),
    );
    // Постфрейм запускает проверки; фейковый checker завершается сразу.
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(calls, 3);
    // Все три строки-результата на месте (прежде построчные апдейты падали).
    expect(find.textContaining('HTTPS 200'), findsNWidgets(3));
    // Проверки идут мимо AppHttpClient — журнал получает их явно.
    expect(LogService.I.where(query: 'diag').length, 3);
  });

  testWidgets('неуспешная проверка показывается ошибкой и попадает в журнал', (
    tester,
  ) async {
    final prefs = await mockPrefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: NetworkDiagnosticsDialog(
                checker: (label, host, {s}) async => HostCheckResult(
                  label: label,
                  ok: false,
                  detail: 'DNS: таймаут',
                  ms: 8000,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('DNS: таймаут'), findsNWidgets(3));
    expect(
      LogService.I
          .where(query: 'diag')
          .every((e) => e.message.contains(': fail —')),
      isTrue,
    );
  });
}
