import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Фидбек 2026-12-10 (п.7): альтернативные иконки — инварианты манифеста.
/// (Паттерн BUG-003: XML-ресурсы Android проверяются тестом до CI.)
void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('каждый вариант иконки — activity-alias с launcher-фильтром', () {
    for (final name in [
      'MainActivityIconOnyx',
      'MainActivityIconAurora',
      'MainActivityIconSunset',
    ]) {
      expect(manifest, contains('android:name=".$name"'));
      final aliasStart = manifest.indexOf('android:name=".$name"');
      final aliasBlock = manifest.substring(
        manifest.lastIndexOf('<activity-alias', aliasStart),
        manifest.indexOf('</activity-alias>', aliasStart),
      );
      expect(
        aliasBlock,
        contains('android.intent.category.LAUNCHER'),
        reason: '$name должен быть launcher-компонентом',
      );
      expect(aliasBlock, contains('android:targetActivity=".MainActivity"'));
    }
  });

  test('все алиасы выключены по умолчанию (включена базовая MainActivity)', () {
    final aliasEntries = RegExp(
      r'<activity-alias[\s\S]*?</activity-alias>',
    ).allMatches(manifest);
    expect(aliasEntries.length, 3);
    for (final m in aliasEntries) {
      expect(
        m.group(0),
        contains('android:enabled="false"'),
        reason: 'по умолчанию включена только базовая MainActivity',
      );
    }
    expect(manifest, contains('android:name=".MainActivity"'));
  });

  test('иконки вариантов различаются и существуют', () {
    final icons = RegExp(
      r'android:(?:roundIcon|icon)="@mipmap/(ic_launcher[a-z_]*)"',
    ).allMatches(manifest).map((m) => m.group(1)!).toSet();
    expect(
      icons,
      containsAll([
        'ic_launcher_onyx',
        'ic_launcher_onyx_round',
        'ic_launcher_aurora',
        'ic_launcher_aurora_round',
        'ic_launcher_sunset',
        'ic_launcher_sunset_round',
      ]),
    );
    for (final icon in icons) {
      final xml = File('android/app/src/main/res/mipmap-anydpi-v26/$icon.xml');
      final png = File('android/app/src/main/res/mipmap-xxxhdpi/$icon.png');
      final exists = xml.existsSync() || png.existsSync();
      expect(exists, isTrue, reason: 'ресурс $icon должен существовать');
    }
  });
}
