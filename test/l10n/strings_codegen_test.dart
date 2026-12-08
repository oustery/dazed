import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_strings.dart';

import 'package:dazed/l10n/strings.dart';
import 'package:dazed/l10n/strings_data.dart';

/// R-07 (итерация «Качество кода»): строки локализации генерируются из
/// единого источника. Проверяются: полнота двух языков, валидность
/// ключей, актуальность генерации и сквозной доступ через геттеры.
void main() {
  test('ключи RU и EN совпадают множественно', () {
    expect(kStringsEn.keys.toSet(), kStringsRu.keys.toSet());
  });

  test('нет пустых значений в обеих картах', () {
    for (final e in kStringsRu.entries) {
      expect(e.value, isNotEmpty, reason: 'пустой ключ ${e.key} (RU)');
    }
    for (final e in kStringsEn.entries) {
      expect(e.value, isNotEmpty, reason: 'пустой ключ ${e.key} (EN)');
    }
  });

  test('все ключи — валидные идентификаторы Dart', () {
    final bad = kStringsRu.keys.where((k) => !isIdentifier(k)).toList();
    expect(bad, isEmpty, reason: 'ключи не годятся для геттеров: $bad');
  });

  test('генерация воспроизводит strings_keys.g.dart (drift-проверка)', () {
    final source = File('lib/l10n/strings_data.dart').readAsStringSync();
    final keys = extractKeys(source, 'kStringsRu');
    expect(keys.length, kStringsRu.length);
    final generated = generateRegistry(keys);
    final actual = File('lib/l10n/strings_keys.g.dart').readAsStringSync();
    expect(
      generated,
      actual,
      reason: 'файл устарел: запустите dart run tool/gen_strings.dart',
    );
  });

  test('сгенерированный mixin покрывает каждый ключ карты', () {
    final generated = File('lib/l10n/strings_keys.g.dart').readAsStringSync();
    for (final key in kStringsRu.keys) {
      expect(
        generated.contains("String get $key => get('$key');"),
        isTrue,
        reason: 'в strings_keys.g.dart нет геттера $key',
      );
    }
  });

  test('геттеры возвращают значения карт (сквозной доступ)', () {
    expect(Strings.ru.appName, kStringsRu['appName']);
    expect(Strings.en.appName, kStringsEn['appName']);
    expect(Strings.ru.cancel, kStringsRu['cancel']);
    expect(Strings.en.retry, kStringsEn['retry']);
    expect(Strings.ru.libraryTitle, kStringsRu['libraryTitle']);
  });

  test('resolve: язык из настроек и системного кода', () {
    expect(Strings.resolve(AppLanguage.russian), same(Strings.ru));
    expect(Strings.resolve(AppLanguage.english), same(Strings.en));
    expect(
      Strings.resolve(AppLanguage.system, systemLocaleCode: 'ru-RU'),
      same(Strings.ru),
    );
    expect(
      Strings.resolve(AppLanguage.system, systemLocaleCode: 'en-US'),
      same(Strings.en),
    );
    expect(
      Strings.resolve(AppLanguage.system, systemLocaleCode: 'de-DE'),
      same(Strings.en),
    );
  });

  test('особые методы (даты, множественные числа) работают', () {
    final dt = DateTime(2026, 12, 7, 10, 30);
    expect(Strings.ru.fmtDateTime(dt), contains('дек'));
    expect(Strings.en.fmtDateTime(dt), contains('Dec'));
    expect(Strings.ru.filesCount(1), contains('1'));
    expect(Strings.ru.filesCount(2), contains('2'));
    expect(Strings.en.filesCount(5), contains('5'));
  });
}
