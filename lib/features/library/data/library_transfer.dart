import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// R-24 (итерация «Продукт и совместимость»): перенос библиотеки между
/// устройствами через системный выбор файлов (SAF). Экспорт — «создать
/// документ», импорт — «открыть документ»; содержимое — JSON-конверт из
/// [LibraryStore.encodeExport]. Абстракция [LibraryFilePort] существует
/// ради тестов: в widget-тестах системный диалог подменяется фейком.

/// Системный выбор файлов для библиотеки.
abstract interface class LibraryFilePort {
  /// Выбор файла импорта; возвращает содержимое или null (отмена/сбой).
  Future<String?> pickJson();

  /// Сохранение экспорта; true — файл записан, false — отмена или сбой.
  Future<bool> saveExport({required String fileName, required String content});
}

/// Реализация поверх file_picker (system file picker, SAF на Android).
class LibraryTransfer implements LibraryFilePort {
  const LibraryTransfer();

  @override
  Future<String?> pickJson() async {
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['json'],
        compressionQuality: 0,
      );
    } on Exception {
      // Платформенный диалог недоступен/отменён — не ошибка данных.
      return null;
    }
    final file = files.firstOrNull;
    if (file == null) return null;
    try {
      final bytes = await file.readAsBytes();
      // allowMalformed: false — битая кодировка честно станет
      // FormatException и попадёт в сообщение «не удалось импортировать».
      return utf8.decode(bytes);
    } on FormatException {
      rethrow;
    }
  }

  @override
  Future<bool> saveExport({
    required String fileName,
    required String content,
  }) async {
    try {
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
        mimeType: 'application/json',
      );
      return uri != null;
    } on Exception {
      return false;
    }
  }
}

/// Порт по умолчанию; в тестах переопределяется override-ом провайдера.
final libraryFilePortProvider = Provider<LibraryFilePort>(
  (ref) => const LibraryTransfer(),
);
