import 'package:dazed/app/app.dart';
import 'package:dazed/features/library/presentation/link_field.dart';
import 'package:dazed/providers/registry.dart';
import 'package:dazed/core/security/url_guard.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.1.16 (волна 1 аудита): поле приёма ссылки на главном экране —
/// распознавание провайдера, валидные/невалидные ссылки, кнопка-глагол.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpField(WidgetTester tester) async {
    // Фиксируем русский язык: строки в тестах ищутся по RU-текстам.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app.language': 'ru',
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: Scaffold(body: LinkField())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> typeUrl(WidgetTester tester, String url) async {
    await tester.enterText(find.byType(TextField), url);
    // Дебаунс валидации — 300 мс.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets('валидная ссылка Mail.ru: бейдж провайдера и кнопка активна', (
    tester,
  ) async {
    await pumpField(tester);
    await typeUrl(tester, 'https://cloud.mail.ru/public/abc/def');
    expect(find.text('Облако Mail.ru'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('валидная ссылка Яндекс Диска: бейдж Яндекса', (tester) async {
    await pumpField(tester);
    await typeUrl(tester, 'https://disk.yandex.ru/d/abc123');
    expect(find.text('Яндекс Диск'), findsOneWidget);
  });

  testWidgets('невалидная ссылка: баннера нет, есть текст ошибки', (
    tester,
  ) async {
    await pumpField(tester);
    await typeUrl(tester, 'https://example.com/page');
    // v0.1.21 (макет CloudBox): кнопка-баннер только для валидных ссылок.
    expect(find.byType(FilledButton), findsNothing);
    expect(
      find.text('Это не похоже на публичную ссылку облака'),
      findsOneWidget,
    );
  });

  test('провайдер распознаёт оба публичных хоста', () {
    final mail = providerRegistry.detect(
      'https://cloud.mail.ru/public/abc/def',
    );
    expect(mail?.provider, ProviderId.mailCloud);
    final yandex = providerRegistry.detect('https://disk.yandex.ru/d/abc123');
    expect(yandex?.provider, ProviderId.yandexDisk);
  });

  test('пустая ссылка не распознаётся', () {
    expect(providerRegistry.detect(''), isNull);
    expect(providerRegistry.detect('не ссылка'), isNull);
  });
}
