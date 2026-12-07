import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/util/file_size.dart';
import 'package:dazed/design_system/components.dart';
import 'package:dazed/design_system/theme.dart';
import 'package:dazed/l10n/strings.dart';

void main() {
  testWidgets('EmptyState показывает заголовок, описание и действие', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: EmptyState(
            icon: Icons.link_outlined,
            title: 'Добавьте первую ссылку',
            body: 'Без аккаунта',
            actionLabel: 'Добавить',
            onAction: () => tapped = true,
          ),
        ),
      ),
    );

    expect(find.text('Добавьте первую ссылку'), findsOneWidget);
    expect(find.text('Без аккаунта'), findsOneWidget);
    expect(find.text('Добавить'), findsOneWidget);

    await tester.tap(find.text('Добавить'));
    expect(tapped, isTrue);
  });

  testWidgets('TagChip отображает метку и иконку', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: TagChip(label: 'Яндекс Диск')),
        ),
      ),
    );
    expect(find.text('Яндекс Диск'), findsOneWidget);
  });

  testWidgets('TagChip fits narrow widths and large text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 100,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: TagChip(
                  label: 'экспериментально',
                  icon: Icons.science_outlined,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  test('Strings.resolve: локализация RU/EN и системного кода', () {
    expect(Strings.resolve(AppLanguage.russian).libraryTitle, 'Библиотека');
    expect(Strings.resolve(AppLanguage.english).libraryTitle, 'Library');
    expect(
      Strings.resolve(
        AppLanguage.system,
        systemLocaleCode: 'ru_RU',
      ).libraryTitle,
      'Библиотека',
    );
    expect(
      Strings.resolve(
        AppLanguage.system,
        systemLocaleCode: 'en_US',
      ).libraryTitle,
      'Library',
    );
    // Неизвестный язык системы -> английский fallback
    expect(
      Strings.resolve(
        AppLanguage.system,
        systemLocaleCode: 'de_DE',
      ).libraryTitle,
      'Library',
    );
  });

  test('Маппинг ошибок: неизвестный код -> общая ошибка, не «сеть»', () {
    final ru = Strings.ru;
    expect(errorMessageByCode('storage', ru).$2, ru.errStorageBody);
    expect(errorMessageByCode('network', ru).$1, ru.errNetworkTitle);
    expect(errorMessageByCode('passwordRequired', ru).$1, ru.errPasswordTitle);
    // Неизвестный код не маскируется под сетевую ошибку (скриншоты v0.1.1).
    final generic = errorMessageByCode('mystery-code', ru);
    expect(generic.$1, ru.errorTitle);
    expect(generic.$2, ru.errGenericBody);
    final en = Strings.en;
    expect(errorMessageByCode('notFound', en).$1, en.errNotFoundTitle);
    expect(errorMessageByCode('mystery-code', en).$2, en.errGenericBody);
  });

  test('Дата по-человечески вместо сырого substring (M3-аудит)', () {
    final dt = DateTime(2025, 12, 6, 13, 47);
    expect(Strings.ru.fmtDateTime(dt), '6 дек 2025, 13:47');
    expect(Strings.en.fmtDateTime(dt), 'Dec 6, 2025, 13:47');
    // Однозначные минуты дополняются нулём.
    expect(
      Strings.ru.fmtDateTime(DateTime(2025, 1, 2, 3, 4)),
      '2 янв 2025, 03:04',
    );
  });

  test('Русское множественное число файлов', () {
    expect(Strings.ru.filesCount(1), '1 файл');
    expect(Strings.ru.filesCount(2), '2 файла');
    expect(Strings.ru.filesCount(5), '5 файлов');
    expect(Strings.ru.filesCount(11), '11 файлов');
    expect(Strings.ru.filesCount(21), '21 файл');
    expect(Strings.ru.filesCount(22), '22 файла');
    expect(Strings.en.filesCount(1), '1 file');
    expect(Strings.en.filesCount(158), '158 files');
  });

  test('Иконка ошибки соответствует её типу', () {
    expect(errorIconByCode('network'), Icons.wifi_off_outlined);
    expect(errorIconByCode('storage'), Icons.sd_card_alert_outlined);
    expect(errorIconByCode('passwordRequired'), Icons.lock_outlined);
    // Неизвестный код — общий значок, а не облако.
    expect(errorIconByCode('mystery-code'), Icons.error_outline);
  });

  test('Строки диагностики и уведомлений присутствуют в обоих локалях', () {
    for (final s in [Strings.ru, Strings.en]) {
      expect(s.diagTitle, isNotEmpty);
      expect(s.diagChecking, isNotEmpty);
      expect(s.diagHint, isNotEmpty);
      expect(s.diagAction, isNotEmpty);
      expect(s.diagHostYandex, isNotEmpty);
      expect(s.diagHostMail, isNotEmpty);
      expect(s.diagHostGitHub, isNotEmpty);
      expect(s.diagDnsFail, isNotEmpty);
      expect(s.notifDownloadDoneTitle, isNotEmpty);
    }
  });

  test('Единицы размеров файлов локализуются', () {
    const ru = FileSizeFormat(
      bytes: 'Б',
      kb: 'КБ',
      mb: 'МБ',
      gb: 'ГБ',
      tb: 'ТБ',
    );
    const en = FileSizeFormat(
      bytes: 'B',
      kb: 'KB',
      mb: 'MB',
      gb: 'GB',
      tb: 'TB',
    );
    expect(ru.format(1024 * 1024), '1 МБ');
    expect(en.format(1024 * 1024), '1 MB');
    expect(ru.format(512), '512 Б');
  });

  test('Темы Quiet Orbit строятся для обеих схем', () {
    expect(buildLightTheme().brightness, Brightness.light);
    expect(buildDarkTheme().brightness, Brightness.dark);
    expect(buildDarkTheme().colorScheme.surface, const Color(0xFF111318));
    expect(buildLightTheme().useMaterial3, isTrue);
  });
}
