import 'dart:async';

import 'package:flutter/services.dart';

import '../design_system/customization.dart';

/// Мост к платформенному коду Android (MainActivity.kt).
///
/// Все данные через канал считаются недоверенными входными данными
/// (раздел 8 плана): входящие ссылки проверяются на стороне Dart.
class DazedPlatform {
  DazedPlatform._();

  static const MethodChannel _channel = MethodChannel('dazed/platform');
  static const EventChannel _intentChannel = EventChannel('dazed/intent');

  static Stream<String>? _intentStream;

  /// Фидбек п.7: смена иконки приложения через activity-alias. Возвращает
  /// false, если платформа не смогла применить вариант (канал отсутствует
  /// в тестах/не-Android среде — выбор остаётся сохранённым в настройках).
  static Future<bool> setAppIcon(AppIconVariant variant) async {
    try {
      return await _channel.invokeMethod<bool>('setAppIcon', {
            'id': variant.id,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Фидбек п.7 (исправление): управляемый перезапуск приложения после
  /// смены иконки — лаунчер гарантированно перерисовывает значок при новом
  /// запуске. На не-Android среде вызов безопасно игнорируется.
  static Future<void> restartApp() async {
    try {
      await _channel.invokeMethod<void>('restartApp');
    } on Exception {
      // MissingPluginException/PlatformException в тестах или при сбое
      // платформы: пользователь остаётся в приложении, иконка применится
      // при следующем ручном запуске.
    }
  }

  /// Поток ссылок, приходящих извне: системное «Поделиться» (ACTION_SEND,
  /// текст) и открытие ссылки (ACTION_VIEW http/https).
  static Stream<String> incomingLinks() {
    _intentStream ??= _intentChannel.receiveBroadcastStream().map(
      (event) => event is String ? event : '',
    );
    return _intentStream!;
  }

  /// Первый ABI из Build.SUPPORTED_ABIS (arm64-v8a или armeabi-v7a).
  static Future<String> deviceAbi() async {
    try {
      return await _channel.invokeMethod<String>('deviceAbi') ?? 'arm64-v8a';
    } on PlatformException {
      return 'arm64-v8a';
    }
  }

  /// versionCode установленного приложения.
  static Future<int> installedVersionCode() async {
    try {
      return await _channel.invokeMethod<int>('installedVersionCode') ?? 0;
    } on PlatformException {
      return 0;
    }
  }

  /// Имя установленной версии (versionName).
  static Future<String> installedVersionName() async {
    try {
      return await _channel.invokeMethod<String>('installedVersionName') ?? '';
    } on PlatformException {
      return '';
    }
  }

  /// Разрешено ли устанавливать APK из этого приложения (Android 8+).
  static Future<bool> canRequestPackageInstalls() async {
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Открыть системные настройки «Установка неизвестных приложений».
  static Future<void> openInstallPermissionSettings() async {
    try {
      await _channel.invokeMethod<void>('openInstallPermissionSettings');
    } on PlatformException {
      // Пользователь остаётся на текущем экране.
    }
  }

  /// Разрешение на уведомления (Android 13+): системный диалог при первом
  /// запуске. На старых Android разрешение выдаётся при установке — true.
  static Future<bool> requestNotificationPermission() async {
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      // Реализация канала отсутствует (тесты, не-Android среда): запрос
      // невозможен — молча считаем отказ, UI не должен падать.
      return false;
    }
  }

  /// Уведомление о завершённой загрузке. false — разрешение не выдано.
  static Future<bool> notifyDownloadDone({
    required String title,
    required String body,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('notifyDownloadDone', {
            'title': title,
            'body': body,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Запуск системного установщика для подписанного APK.
  /// Возвращает false, если разрешение на установку не выдано.
  static Future<bool> installApk(String absolutePath) async {
    try {
      return await _channel.invokeMethod<bool>('installApk', {
            'path': absolutePath,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Foreground-служба загрузок (R-01, итерация «Надёжность»): пока есть
  /// активные задачи, сервис держит процесс приоритетным и частичный
  /// wake lock — уход с экрана, блокировка телефона и Doze не прерывают
  /// скачивание. Ошибки канала не мешают загрузке: служба — усиление,
  /// а не условие работы.
  static Future<bool> startDownloadForeground() async {
    try {
      return await _channel.invokeMethod<bool>('startDownloadForeground') ??
          false;
    } on Exception {
      // MissingPluginException в тестах/на старте — служба недоступна.
      return false;
    }
  }

  static Future<void> stopDownloadForeground() async {
    try {
      await _channel.invokeMethod<void>('stopDownloadForeground');
    } on Exception {
      // Служба не запускалась (или нет обработчика в тестах) — нечего останавливать.
    }
  }

  /// Обновление постоянного уведомления службы: имя файла и прогресс.
  static Future<void> updateDownloadNotification({
    required String title,
    required String text,
  }) async {
    try {
      await _channel.invokeMethod<void>('updateDownloadNotification', {
        'title': title,
        'text': text,
      });
    } on Exception {
      // Уведомление недоступно (разрешение не выдано) — загрузка продолжается.
    }
  }

  /// Поделиться файлом через системный лист (экспорт без SAF-выбора папки).
  static Future<void> shareFile(String absolutePath, String mime) async {
    try {
      await _channel.invokeMethod<void>('shareFile', {
        'path': absolutePath,
        'mime': mime,
      });
    } on PlatformException {
      // Пользователь остаётся на текущем экране.
    }
  }

  /// v0.1.22: переход в picture-in-picture (макет CloudBox — кнопка PiP
  /// в доке плеера). На Android < 8 или при отказе системы — no-op:
  /// пользователь остаётся в плеере.
  static Future<void> enterPictureInPicture() async {
    try {
      await _channel.invokeMethod<void>('enterPip');
    } on PlatformException {
      // PiP недоступен — не критично.
    }
  }

  /// Открывает системный диалог «Сохранить в…» (ACTION_CREATE_DOCUMENT) и
  /// копирует файл в выбранное место. Возвращает true при успехе.
  static Future<bool> exportFile(
    String absolutePath,
    String fileName,
    String mime,
  ) async {
    try {
      return await _channel.invokeMethod<bool>('exportFile', {
            'path': absolutePath,
            'fileName': fileName,
            'mime': mime,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// v0.1.16: выбор папки для копий готовых файлов
  /// (SAF ACTION_OPEN_DOCUMENT_TREE, с долговременным правом доступа).
  /// Возвращает tree-URI или null (отказ пользователя / сбой платформы).
  static Future<String?> pickDownloadDir() async {
    try {
      return await _channel.invokeMethod<String>('pickDownloadDir');
    } on PlatformException {
      return null;
    }
  }

  /// v0.1.16: копия файла в выбранную SAF-папку. Возвращает true при
  /// успехе; коллизии имён Android разрешает суффиксом « (1)».
  static Future<bool> copyToDownloadDir(
    String absolutePath,
    String treeUri, {
    required String fileName,
    required String mime,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('copyToDownloadDir', {
            'path': absolutePath,
            'treeUri': treeUri,
            'fileName': fileName,
            'mime': mime,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }
}
