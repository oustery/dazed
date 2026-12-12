import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../app/app.dart';
import '../../../app/platform_channel.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/app_http.dart';
import '../../../core/util/file_size.dart';
import 'update_keys.dart';
import 'update_manifest.dart';

/// Провайдер сервиса обновлений.
final updateServiceProvider = Provider<UpdateService>(
  (ref) => UpdateService(ref),
);

sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

class UpdateUpToDate extends UpdateCheckResult {
  const UpdateUpToDate();
}

class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable({
    required this.manifest,
    required this.apk,
    required this.apkUrl,
    required this.versionName,
  });
  final UpdateManifest manifest;
  final UpdateApk apk;
  final String apkUrl;
  final String versionName;
}

class UpdateUnavailable extends UpdateCheckResult {
  const UpdateUnavailable(this.reasonCode);
  final String reasonCode;
}

/// v0.1.33: пользователь отменил загрузку на экране обновления. Отдельный
/// тип: «отмена» не IntegrityError и не сеть — экран тихо возвращается в
/// исходное состояние, без тоста об ошибке.
class UpdateCancelled implements Exception {
  const UpdateCancelled();
}

/// Сервис обновлений: проверка последнего стабильного релиза GitHub,
/// проверка подписи манифеста, загрузка и проверка APK (раздел 9 плана).
/// Сеть или недоступный GitHub не блокируют приложение.
class UpdateService {
  UpdateService(this._ref);

  final Ref _ref;
  static const String _latestApi = kRepositoryApi;

  static const Set<String> _allowedHosts = {
    'api.github.com',
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'raw.githubusercontent.com',
  };

  AppHttpClient _client() => AppHttpClient(
    hostValidator: (uri) {
      final host = uri.host.toLowerCase();
      if (uri.scheme != 'https') return false;
      return _allowedHosts.contains(host);
    },
  );

  SharedPreferences get _prefs => _ref.read(sharedPreferencesProvider);

  /// Проверка с ограничением частоты (не чаще суток) либо принудительная.
  Future<UpdateCheckResult> check({bool force = false}) async {
    final last = _prefs.getInt('updates.lastCheckMs') ?? 0;
    final since = DateTime.now().millisecondsSinceEpoch - last;
    if (!force && since < const Duration(hours: 24).inMilliseconds) {
      return const UpdateUpToDate();
    }
    try {
      final result = await _fetchLatest();
      await _prefs.setInt(
        'updates.lastCheckMs',
        DateTime.now().millisecondsSinceEpoch,
      );
      return result;
    } on AppError catch (e) {
      return UpdateUnavailable(e.code);
    } catch (_) {
      return const UpdateUnavailable('network');
    }
  }

  Future<UpdateCheckResult> _fetchLatest() async {
    final client = _client();
    try {
      final releaseResp = await client.get(Uri.parse(_latestApi));
      if (releaseResp.status != 200) {
        throw errorFromHttpStatus(
          releaseResp.status,
          providerDetail: 'release',
        );
      }
      Map<String, dynamic> release;
      try {
        release = jsonDecode(releaseResp.bodyText) as Map<String, dynamic>;
      } on FormatException {
        throw const ProviderChangedError('release-not-json');
      }
      if (release['draft'] == true || release['prerelease'] == true) {
        // Берём только последний стабильный опубликованный релиз.
        throw const NotFoundError('no-stable-release');
      }
      final assets = release['assets'];
      if (assets is! List) throw const ProviderChangedError('no-assets');

      String? manifestUrl;
      String? manifestSigUrl;
      String? versionName = release['tag_name'] as String?;
      for (final a in assets.whereType<Map<String, dynamic>>()) {
        final name = a['name'] as String? ?? '';
        final url = a['browser_download_url'] as String? ?? '';
        if (name == 'update.json') manifestUrl = url;
        if (name == 'update.json.sig') manifestSigUrl = url;
      }
      if (manifestUrl == null || manifestSigUrl == null) {
        throw const NotFoundError('manifest-missing');
      }

      // 1. Подпись манифеста ДО разбора содержимого (раздел 9 плана).
      final manifestResp = await client.get(Uri.parse(manifestUrl));
      final sigResp = await client.get(Uri.parse(manifestSigUrl));
      if (manifestResp.status != 200 || sigResp.status != 200) {
        throw const NetworkError('manifest-download');
      }
      final signatureOk = await _verifyManifestSignature(
        manifestResp.bodyBytes,
        sigResp.bodyBytes,
      );
      if (!signatureOk) {
        throw const IntegrityError('manifest-signature');
      }

      // 2. Разбор и проверки манифеста.
      // Кодировка (фидбек 2026-12-10): release-asset отдаётся как
      // application/octet-stream без charset — текст манифеста
      // (единственный источник кириллицы) декодируется явно из bytes,
      // подпись которых уже проверена.
      final manifest = UpdateManifest.parse(
        utf8.decode(manifestResp.bodyBytes, allowMalformed: true),
      );
      final installed = await DazedPlatform.installedVersionCode();
      final abi = await DazedPlatform.deviceAbi();
      final apk = manifest.selectApk(
        abi,
        expectedPackageId: kExpectedPackageId,
      );
      if (apk == null) {
        throw const UnsupportedError('abi-not-in-manifest');
      }
      // v0.1.14: установленная версия == версии релиза — норма («версия
      // актуальна»), а не сбой проверки. Прежде это был UnsupportedError
      // ('not-newer-than-installed'), который check() клал в
      // UpdateUnavailable('network') — полевой лог v0.1.13 показывал
      // «проверка не удалась» на каждом актуальном устройстве.
      if (apk.versionCode <= installed) {
        return const UpdateUpToDate();
      }
      // Находим URL APK по имени файла среди assets.
      String? apkUrl;
      for (final a in assets.whereType<Map<String, dynamic>>()) {
        if (a['name'] == apk.fileName) {
          apkUrl = a['browser_download_url'] as String?;
        }
      }
      if (apkUrl == null) throw const IntegrityError('apk-asset-missing');

      return UpdateAvailable(
        manifest: manifest,
        apk: apk,
        apkUrl: apkUrl,
        versionName: versionName ?? manifest.version,
      );
    } finally {
      client.close();
    }
  }

  Future<bool> _verifyManifestSignature(
    List<int> manifest,
    List<int> signature,
  ) async {
    try {
      final pubBytes = base64Decode(kManifestPublicKeyBase64);
      // DER SPKI (44 байта) или raw (32 байта).
      final rawKey = pubBytes.length == 44 ? pubBytes.sublist(12) : pubBytes;
      final algorithm = Ed25519();
      return await algorithm.verify(
        manifest,
        signature: Signature(
          signature,
          publicKey: SimplePublicKey(rawKey, type: KeyPairType.ed25519),
        ),
      );
    } on FormatException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Загрузка APK в приватный кеш с проверкой размера и SHA-256.
  /// При любой ошибке проверки файл не считается пригодным к установке.
  ///
  /// v0.1.33: [cancelled] опрашивается между чанками — загрузка на экране
  /// обновления отменяется («Отменить» или уход со экрана), частичный
  /// файл удаляется. Без колбэка поведение прежнее.
  Future<String> downloadApk(
    UpdateAvailable available, {
    required void Function(int received, int? total) onProgress,
    bool Function()? cancelled,
  }) async {
    final cache = await getTemporaryDirectory();
    final dir = Directory('${cache.path}${Platform.pathSeparator}update');
    if (!await dir.exists()) await dir.create(recursive: true);
    final target = File(
      '${dir.path}${Platform.pathSeparator}${available.apk.fileName}',
    );

    final client = _client();
    try {
      final resp = await client.getStream(Uri.parse(available.apkUrl));
      if (resp.statusCode != 200) {
        throw NetworkError('apk-download-${resp.statusCode}');
      }
      final sink = target.openWrite();
      var received = 0;
      final digest = _StreamingSha256();
      try {
        await for (final chunk in resp.stream) {
          if (cancelled?.call() == true) {
            // Частичный файл не годится для установки и занимает место.
            await sink.close();
            if (await target.exists()) await target.delete();
            throw const UpdateCancelled();
          }
          sink.add(chunk);
          digest.add(chunk);
          received += chunk.length;
          onProgress(received, available.apk.sizeBytes);
        }
        await sink.flush();
        await sink.close();
      } catch (e) {
        try {
          await sink.close();
        } catch (_) {}
        rethrow;
      }

      // Размер и hash рядом с файлом сами по себе не защищают от подмены —
      // они проверяются ПОДПИСАННЫМ манифестом (раздел 9 плана).
      if (received != available.apk.sizeBytes) {
        await target.delete();
        throw const IntegrityError('apk-size');
      }
      if (digest.hex() != available.apk.sha256.toLowerCase()) {
        await target.delete();
        throw const IntegrityError('apk-sha256');
      }
      return target.path;
    } finally {
      client.close();
    }
  }

  /// Запуск установки: проверка разрешения, запуск системного установщика.
  Future<bool> install(String apkPath) async {
    final canInstall = await canRequestInstall();
    if (!canInstall) {
      await openInstallPermissionSettings();
      return false;
    }
    return DazedPlatform.installApk(apkPath);
  }

  /// v0.1.33: разрешения на установку — через сервис (экран обновления
  /// и тесты работают с подменой; прямые вызовы DazedPlatform в UI —
  /// только внутри сервиса).
  Future<bool> canRequestInstall() => DazedPlatform.canRequestPackageInstalls();

  Future<void> openInstallPermissionSettings() =>
      DazedPlatform.openInstallPermissionSettings();
}

/// Потоковый SHA-256 при скачивании APK.
class _StreamingSha256 {
  final _DigestSink _sink = _DigestSink();
  late final Sink<List<int>> _converter = sha256.startChunkedConversion(_sink);

  void add(List<int> chunk) {
    _converter.add(chunk);
  }

  String hex() {
    _converter.close();
    return _sink.value!.toString();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Диалоговое форматирование размера — единая точка.
String formatUpdateSize(int bytes) {
  const fmt = FileSizeFormat();
  return fmt.format(bytes);
}
