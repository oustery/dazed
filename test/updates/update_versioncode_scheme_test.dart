import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Регресс-тест v0.1.23: build number в pubspec обязан расти по схеме
/// major*100000+minor*1000+patch. Прежде во всех релизах стояло «+1»:
/// Flutter split-per-abi добавляет только ABI-смещение (v7a +1, arm64 +2),
/// versionCode APK = build*1000 + abiIndex был одинаковым у v0.1.20 /
/// 0.1.21 / 0.1.22 (1001/2001) — UpdateService._fetchLatest сравнивал
/// apk.versionCode (2001) <= installed (2001) и возвращал «версия
/// актуальна»: обновление не находилось и не скачивалось.
void main() {
  // versionCode arm64 релизов до фикса (из их update.json на GitHub) —
  // ниже этой планки обновление с установленной v0.1.22 не предлагалось.
  const int lastBrokenArm64Code = 2001;

  RegExpMatch? parseVersion() => RegExp(
    r'^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$',
    multiLine: true,
  ).firstMatch(File('pubspec.yaml').readAsStringSync());

  test('pubspec build number следует схеме major*100000+minor*1000+patch', () {
    final match = parseVersion();
    expect(match, isNotNull, reason: 'pubspec.yaml должен содержать version');
    final major = int.parse(match!.group(1)!);
    final minor = int.parse(match.group(2)!);
    final patch = int.parse(match.group(3)!);
    final build = int.parse(match.group(4)!);
    expect(build, greaterThan(1), reason: 'build number «+1» — источник бага');
    expect(build, major * 100000 + minor * 1000 + patch);
  });

  test('versionCode arm64 нового релиза выше последнего сломанного', () {
    final match = parseVersion();
    expect(match, isNotNull, reason: 'pubspec.yaml должен содержать version');
    final build = int.parse(match!.group(4)!);
    // ABI-смещение arm64 = +2 (наблюдается в update.json релизов).
    final arm64Code = build * 1000 + 2;
    expect(arm64Code, greaterThan(lastBrokenArm64Code));
    // И armv7 (+1) выше arm64 предыдущей схемы — установка из APK тоже
    // требует роста versionCode на стороне Android.
    expect(build * 1000 + 1, greaterThan(lastBrokenArm64Code));
  });
}
