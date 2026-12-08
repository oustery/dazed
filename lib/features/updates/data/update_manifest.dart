import 'dart:convert';

import '../../../core/errors/app_error.dart';

/// Информация об APK в манифесте.
class UpdateApk {
  const UpdateApk({
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.versionCode,
  });

  final String fileName;
  final int sizeBytes;
  final String sha256;

  /// Фактический versionCode этого APK (Flutter добавляет ABI-смещение).
  final int versionCode;
}

/// Update manifest (раздел 9 плана): подписывается Ed25519 в release CI,
/// проверяется приложением перед любым использованием APK.
class UpdateManifest {
  const UpdateManifest({
    required this.manifestVersion,
    required this.version,
    required this.versionCode,
    required this.packageId,
    required this.minSdk,
    required this.releaseDate,
    required this.notes,
    required this.apks,
  });

  final int manifestVersion;
  final String version;
  final int versionCode;
  final String packageId;
  final int minSdk;
  final String releaseDate;
  final String notes;
  final Map<String, UpdateApk> apks;

  static UpdateManifest parse(String raw) {
    Map<String, dynamic> json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } on FormatException {
      throw const ProviderChangedError('manifest-not-json');
    }
    final manifestVersion = json['manifestVersion'];
    if (manifestVersion != 1) {
      throw const UnsupportedError('manifest-version');
    }
    final version = json['version'] as String?;
    final versionCode = json['versionCode'] as int?;
    final packageId = json['packageId'] as String?;
    if (version == null || versionCode == null || packageId == null) {
      throw const ProviderChangedError('manifest-fields');
    }
    final apksRaw = json['apks'];
    if (apksRaw is! Map<String, dynamic>) {
      throw const ProviderChangedError('manifest-apks');
    }
    final apks = apksRaw.map((k, v) {
      final entry = v as Map<String, dynamic>;
      return MapEntry(
        k,
        UpdateApk(
          fileName: entry['fileName'] as String? ?? '',
          sizeBytes: entry['sizeBytes'] as int? ?? 0,
          sha256: entry['sha256'] as String? ?? '',
          versionCode: entry['versionCode'] as int? ?? 0,
        ),
      );
    });
    return UpdateManifest(
      manifestVersion: manifestVersion as int,
      version: version,
      versionCode: versionCode,
      packageId: packageId,
      minSdk: json['minSdk'] as int? ?? 24,
      releaseDate: json['releaseDate'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      apks: apks,
    );
  }

  /// Пригодность для устройства: ABI, packageId.
  ///
  /// v0.1.14: монотонный рост versionCode здесь НЕ проверяется. «Установлена
  /// актуальная версия» — норма, а не ошибка: прежде выборка бросала
  /// UnsupportedError('not-newer-than-installed'), check() переводил его в
  /// UpdateUnavailable('network'), и каждое обновление до последней версии
  /// логировалось как сбой проверки обновлений (полевой лог v0.1.13).
  /// Сравнение versionCode перенесено в UpdateService._fetchLatest.
  UpdateApk? selectApk(String deviceAbi, {required String expectedPackageId}) {
    if (packageId != expectedPackageId) {
      throw const InvalidLinkError('package-id-mismatch');
    }
    return apks[deviceAbi] ?? apks['arm64-v8a'];
  }
}
