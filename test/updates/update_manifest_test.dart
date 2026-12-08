import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:cryptography/cryptography.dart';
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/features/updates/data/update_manifest.dart';

UpdateManifest manifestFixture() {
  const raw = '''
{
  "manifestVersion": 1,
  "version": "0.2.0",
  "versionCode": 2,
  "packageId": "io.github.oustery.dazed",
  "minSdk": 24,
  "releaseDate": "2026-12-06T12:00:00Z",
  "notes": "Исправления",
  "apks": {
    "arm64-v8a": {
      "fileName": "Dazed-0.2.0-arm64-v8a.apk",
      "sizeBytes": 12345678,
      "sha256": "aabbcc",
      "versionCode": 2002
    },
    "armeabi-v7a": {
      "fileName": "Dazed-0.2.0-armeabi-v7a.apk",
      "sizeBytes": 11111111,
      "sha256": "ddeeff",
      "versionCode": 1002
    }
  }
}
''';
  return UpdateManifest.parse(raw);
}

void main() {
  group('UpdateManifest.parse', () {
    test('валидный манифест разбирается', () {
      final m = manifestFixture();
      expect(m.version, '0.2.0');
      expect(m.versionCode, 2);
      expect(m.apks.length, 2);
      expect(m.apks['arm64-v8a']!.sizeBytes, 12345678);
      expect(m.apks['arm64-v8a']!.versionCode, 2002);
    });

    test('не-JSON -> ProviderChangedError', () {
      expect(
        () => UpdateManifest.parse('<html/>'),
        throwsA(isA<ProviderChangedError>()),
      );
    });

    test('чужая schemaVersion -> UnsupportedError', () {
      expect(
        () => UpdateManifest.parse(
          jsonEncode({
            'manifestVersion': 999,
            'version': '1',
            'versionCode': 1,
            'packageId': 'x',
            'apks': <String, dynamic>{},
          }),
        ),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('неполные поля -> ProviderChangedError', () {
      expect(
        () => UpdateManifest.parse(jsonEncode({'manifestVersion': 1})),
        throwsA(isA<ProviderChangedError>()),
      );
    });
  });

  group('selectApk', () {
    test('выбирает arm64 на arm64-устройстве', () {
      final apk = manifestFixture().selectApk(
        'arm64-v8a',
        expectedPackageId: 'io.github.oustery.dazed',
      );
      expect(apk!.fileName, 'Dazed-0.2.0-arm64-v8a.apk');
    });

    test('R-14: выбирает x86_64 на эмуляторе/Chromebook', () {
      // Манифест без x86_64-ветки: устройство x86_64 получает fallback на
      // arm64 (безопасный дефолт, но ставить arm64 на x86_64 нельзя —
      // поэтому релиз обязан публиковать x86_64-ветку).
      expect(
        manifestFixture()
            .selectApk('x86_64', expectedPackageId: 'io.github.oustery.dazed')!
            .fileName,
        'Dazed-0.2.0-arm64-v8a.apk',
      );

      // Релизный манифест v0.1.8+ содержит x86_64-ветку — она выбирается.
      const withX8664 = '''
{
  "manifestVersion": 1,
  "version": "0.2.0",
  "versionCode": 2,
  "packageId": "io.github.oustery.dazed",
  "minSdk": 24,
  "releaseDate": "2026-12-06T12:00:00Z",
  "notes": "",
  "apks": {
    "arm64-v8a": {
      "fileName": "Dazed-0.2.0-arm64-v8a.apk",
      "sizeBytes": 12345678,
      "sha256": "aabbcc",
      "versionCode": 2002
    },
    "x86_64": {
      "fileName": "Dazed-0.2.0-x86_64.apk",
      "sizeBytes": 14000000,
      "sha256": "ccbbaa",
      "versionCode": 4002
    }
  }
}
''';
      final m = UpdateManifest.parse(withX8664);
      final apk = m.selectApk(
        'x86_64',
        expectedPackageId: 'io.github.oustery.dazed',
      );
      expect(apk!.fileName, 'Dazed-0.2.0-x86_64.apk');
      expect(apk.versionCode, 4002);
    });

    test('v0.1.14: версия не новее установленной — apk возвращается', () {
      // «Установлена актуальная версия» — норма, а не ошибка: решение
      // (UpdateUpToDate vs UpdateAvailable) принимает UpdateService по
      // сравнению versionCode, selectApk выбирает только пригодный apk.
      // Прежде selectApk бросал UnsupportedError — check() переводил его
      // в UpdateUnavailable('network'), и лог v0.1.13 показывал
      // «проверка не удалась» на каждом актуальном устройстве.
      final apk = manifestFixture().selectApk(
        'arm64-v8a',
        expectedPackageId: 'io.github.oustery.dazed',
      );
      expect(apk, isNotNull);
      // Явно демонстрируем сценарий «не новее»: apk.versionCode (2002)
      // <= installedVersionCode (5002) — ветка UpdateUpToDate в сервисе.
      expect(apk!.versionCode <= 5002, isTrue);
    });

    test('чужой packageId -> InvalidLinkError', () {
      expect(
        () => manifestFixture().selectApk(
          'arm64-v8a',
          expectedPackageId: 'com.other.app',
        ),
        throwsA(isA<InvalidLinkError>()),
      );
    });

    test('неизвестный ABI -> fallback на arm64-v8a', () {
      final apk = manifestFixture().selectApk(
        'mips',
        expectedPackageId: 'io.github.oustery.dazed',
      );
      expect(apk, isNotNull);
    });

    test('v0.1.14: решение «новее?» — по per-ABI versionCode в сервисе', () {
      // Метод isNewerThan из манифеста удалён вместе с броском
      // UnsupportedError: сравнение versionCode выполняет UpdateService
      // (_fetchLatest): apk.versionCode > installed -> UpdateAvailable,
      // иначе UpdateUpToDate. Здесь фиксируем контракт per-ABI кодов.
      final m = manifestFixture();
      final apk = m.selectApk(
        'arm64-v8a',
        expectedPackageId: 'io.github.oustery.dazed',
      );
      expect(apk!.versionCode, 2002);
      expect(apk.versionCode > 1001, isTrue);
      expect(apk.versionCode > 2002, isFalse);
    });
  });

  group('подпись манифеста (Ed25519)', () {
    test(
      'корректная подпись подтверждается, изменённый документ — нет',
      () async {
        final algorithm = Ed25519();
        final keyPair = await algorithm.newKeyPair();
        final publicKey = await keyPair.extractPublicKey();

        const message = '{"manifestVersion":1,"version":"0.2.0"}';
        final signature = await algorithm.sign(
          utf8.encode(message),
          keyPair: keyPair,
        );

        final verifier = UpdateManifestVerifier(publicKey.bytes);
        expect(
          await verifier.verify(utf8.encode(message), signature.bytes),
          isTrue,
        );
        expect(
          await verifier.verify(
            utf8.encode('$message "tampered":1}'),
            signature.bytes,
          ),
          isFalse,
        );
      },
    );
  });
}

/// Локальная утилита проверки подписи (для теста); продакшн-проверка
/// живёт в UpdateService.
class UpdateManifestVerifier {
  UpdateManifestVerifier(this.publicKeyBytes);

  final List<int> publicKeyBytes;

  Future<bool> verify(List<int> message, List<int> signature) async {
    try {
      return await Ed25519().verify(
        message,
        signature: Signature(
          signature,
          publicKey: SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
