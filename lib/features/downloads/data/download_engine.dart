import 'dart:async';

import 'package:http/http.dart' as http;

import 'dart:convert';
import 'dart:io';

import '../../../core/errors/app_error.dart';
import '../../../core/log/log_service.dart';
import '../../../core/network/app_http.dart';
import '../../../core/security/sanitize.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../domain/download_task.dart';
import 'resume_policy.dart';

/// Журнал частично скачанного файла (раздел 7 плана, п. 3).
/// Прогресс сохраняется атомарно; частичный файл никогда не выдаётся за готовый.
class DownloadJournal {
  const DownloadJournal({
    required this.received,
    this.totalSize,
    this.etag,
    this.lastModified,
    this.fileName,
  });

  final int received;
  final int? totalSize;
  final String? etag;
  final String? lastModified;
  final String? fileName;

  Map<String, dynamic> toJson() => {
    'received': received,
    if (totalSize != null) 'totalSize': totalSize,
    if (etag != null) 'etag': etag,
    if (lastModified != null) 'lastModified': lastModified,
    if (fileName != null) 'fileName': fileName,
  };

  static DownloadJournal fromJson(Map<String, dynamic> json) => DownloadJournal(
    received: json['received'] as int? ?? 0,
    totalSize: json['totalSize'] as int?,
    etag: json['etag'] as String?,
    lastModified: json['lastModified'] as String?,
    fileName: json['fileName'] as String?,
  );

  static Future<DownloadJournal?> load(File file) async {
    if (!await file.exists()) return null;
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return DownloadJournal.fromJson(json);
    } on FormatException {
      return null;
    }
  }

  static Future<void> save(File file, DownloadJournal journal) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(journal.toJson()), flush: true);
    try {
      await tmp.rename(file.path);
    } on FileSystemException {
      await file.writeAsString(jsonEncode(journal.toJson()), flush: true);
      if (await tmp.exists()) await tmp.delete();
    }
  }
}

/// Исключение-маркер «задача на паузе»: временные файлы сохраняются.
class PausedSignal implements Exception {
  const PausedSignal();
}

/// Сигнал завершения успехом, передаваемый наружу.
class DownloadResult {
  const DownloadResult({required this.finalPath, required this.sizeBytes});
  final String finalPath;
  final int sizeBytes;
}

typedef DownloadProgress =
    void Function(int received, int? total, int speedBytesPerSec);

/// Движок загрузки: один поток, проверка Range, журнал, возобновление,
/// retry с backoff и Retry-After (раздел 7 плана).
///
/// Параллельная многопоточная загрузка сознательно не включается: она
/// допускается только после подтверждённого корректного 206 с полным
/// Content-Range; один поток — полноценный fallback. Смена URL (истечение
/// временной ссылки) подтверждается по размеру/ETag: без валидатора
/// сомнительные фрагменты не склеиваются — загрузка начинается заново.
class DownloadEngine {
  DownloadEngine({required AppHttpClient httpClient}) : _http = httpClient;

  final AppHttpClient _http;
  final FileNameSanitizer _sanitizer = const FileNameSanitizer();

  static const int _maxRetries = 5;

  Future<DownloadResult> run({
    required DownloadTask task,
    required ResolvedLink link,
    required CloudProvider provider,
    required Directory workRoot,
    required DownloadProgress onProgress,
    required Future<bool> Function() isPauseRequested,
    required bool Function() isCancelRequested,
  }) async {
    final taskDir = Directory(
      '${workRoot.path}${Platform.pathSeparator}t_${task.id}',
    );
    LogService.I.info(
      LogCategory.downloads,
      'download start: ${task.fileName} (task ${task.id})',
    );
    if (isCancelRequested()) {
      await _deleteDir(taskDir);
      throw const CancelledError('before-start');
    }
    if (!await taskDir.exists()) {
      await taskDir.create(recursive: true);
    }

    final safeName = _sanitizer.sanitize(task.fileName);
    final partFile = File(
      '${taskDir.path}${Platform.pathSeparator}$safeName.part',
    );
    final journalFile = File(
      '${taskDir.path}${Platform.pathSeparator}journal.json',
    );

    var received = 0;
    DownloadJournal? journal = await DownloadJournal.load(journalFile);
    if (journal != null && journal.received > 0 && await partFile.exists()) {
      received = journal.received;
    } else {
      journal = null;
      received = 0;
    }

    var lastProgressAt = DateTime.now();
    var lastJournalAt = DateTime.now();
    var speedWindowBytes = 0;
    var speedWindowStart = DateTime.now();
    var lastSpeed = 0;

    Object? lastError;
    for (var attempt = 1; attempt <= _maxRetries; attempt++) {
      if (isCancelRequested()) {
        await _deleteDir(taskDir);
        throw const CancelledError('cancelled');
      }
      if (await isPauseRequested()) {
        // Сохраняем позицию и выходим: возобновление продолжит с журнала.
        await DownloadJournal.save(
          journalFile,
          DownloadJournal(
            received: received,
            totalSize: journal?.totalSize,
            etag: journal?.etag,
            lastModified: journal?.lastModified,
            fileName: safeName,
          ),
        );
        LogService.I.info(
          LogCategory.downloads,
          'download pause: $safeName на $received B',
        );
        throw const PausedSignal();
      }

      try {
        // 1. Свежий временный URL при каждой попытке (истечение — норма).
        final urlStr = await provider.resolveDownloadUrl(
          link,
          identity: task.identity,
        );
        final uri = Uri.parse(urlStr);

        // 2. Запрос с Range от текущей позиции. Для не-возобновляемых
        // источников (Mega: CBC-поток нельзя продолжить с середины,
        // фидбек п.6) — полная загрузка без Range.
        final headers = {
          ...provider.downloadHeaders(),
          if (provider.capabilities.resumable) 'Range': 'bytes=$received-',
        };
        final response = await _http.getStream(uri, headers: headers);
        // v0.1.32 (исправление): таймаут getStream ограничивает только
        // получение заголовков. Обрыв соединения без RST (Wi-Fi пропал,
        // NAT-таймаут) оставлял await for висеть навечно: флаги паузы и
        // отмены проверяются только МЕЖДУ чанками, чанков нет — задача
        // вечно «running», слот занят, кнопки не действуют. Watchdog:
        // молчание тела дольше 90 с → NetworkError → failed + докачка.
        final watchdog = response.stream.timeout(
          const Duration(seconds: 90),
          onTimeout: (sink) =>
              sink.addError(const NetworkError('download-stall')),
        );
        final status = response.statusCode;

        // 3. Решение о возобновлении (R-18): чистый автомат ResumePolicy
        // + ChunkValidator вместо процедурных флагов. Ветвления покрыты
        // табличными тестами (test/downloads/resume_policy_test.dart).
        final contentRange = _hdr(response, 'content-range');
        final etag = _hdr(response, 'etag');
        final lastModified = _hdr(response, 'last-modified');
        final decision = const ResumePolicy().decide(
          ResumeInput(
            status: status,
            received: received,
            journalTotalSize: journal?.totalSize,
            journalEtag: journal?.etag,
            contentRange: _parseContentRange(contentRange),
            etag: etag,
            contentLength: _parseContentLength(
              _hdr(response, 'content-length'),
            ),
          ),
        );

        switch (decision.action) {
          case ResumeAction.rejectStatus:
            await response.stream.drain<void>().catchError((_) {});
            throw mapProviderError(
              status: status,
              body: null,
              looksLikePassword: (_) => false,
              detail: decision.reason,
            );
          case ResumeAction.complete:
            // Файл уже полный (416 при полной записи) — завершаем без сети.
            await _finalize(
              partFile,
              taskDir,
              journalFile,
              safeName,
              received,
              workRoot,
            );
            return DownloadResult(
              finalPath: '${workRoot.path}${Platform.pathSeparator}$safeName',
              sizeBytes: received,
            );
          case ResumeAction.restart:
            received = 0;
            journal = null;
            if (await partFile.exists()) await partFile.delete();
            // Повторная попытка в том же цикле без расходования attempt:
            attempt--;
            continue;
          case ResumeAction.resume:
            break;
        }

        final totalSize = decision.totalSize;
        if (status == 206 && journal == null) {
          // Первая порция: фиксируем валидаторы для будущей докачки.
          journal = DownloadJournal(
            received: received,
            totalSize: totalSize,
            etag: etag,
            lastModified: lastModified,
            fileName: safeName,
          );
        }

        // 4. Потоковая запись.
        final sink = partFile.openWrite(
          mode: received > 0 && status == 206
              ? FileMode.append
              : FileMode.write,
        );
        try {
          // Расшифровка на лету (Mega): обёртка провайдера; обычные
          // провайдеры возвращают поток без изменений. byteOffset —
          // позиция продолжения при докачке (CTR-счётчик Mega),
          // identity — узел папки (ключи Mega из кэша листинга).
          await for (final chunk in provider.transformDownload(
            link,
            watchdog,
            byteOffset: status == 206 ? received : 0,
            identity: task.identity,
          )) {
            if (isCancelRequested()) {
              await sink.flush();
              await sink.close();
              await _deleteDir(taskDir);
              throw const CancelledError('cancelled');
            }
            if (await isPauseRequested()) {
              await sink.flush();
              await sink.close();
              await DownloadJournal.save(
                journalFile,
                DownloadJournal(
                  received: received,
                  totalSize: totalSize ?? journal?.totalSize,
                  etag: etag ?? journal?.etag,
                  lastModified: lastModified ?? journal?.lastModified,
                  fileName: safeName,
                ),
              );
              throw const PausedSignal();
            }
            sink.add(chunk);
            received += chunk.length;
            speedWindowBytes += chunk.length;

            final now = DateTime.now();
            if (now.difference(lastProgressAt).inMilliseconds >= 250) {
              final windowMs = now.difference(speedWindowStart).inMilliseconds;
              if (windowMs > 0) {
                lastSpeed = (speedWindowBytes * 1000 / windowMs).round();
                speedWindowBytes = 0;
                speedWindowStart = now;
              }
              onProgress(received, totalSize, lastSpeed);
              lastProgressAt = now;
            }
            if (now.difference(lastJournalAt).inMilliseconds >= 2000) {
              await DownloadJournal.save(
                journalFile,
                DownloadJournal(
                  received: received,
                  totalSize: totalSize ?? journal?.totalSize,
                  etag: etag ?? journal?.etag,
                  lastModified: lastModified ?? journal?.lastModified,
                  fileName: safeName,
                ),
              );
              lastJournalAt = now;
            }
            if (totalSize != null && received > totalSize) {
              throw ProviderChangedError('oversized-stream');
            }
          }
          await sink.flush();
          await sink.close();

          // 5. Контроль итогового размера.
          if (totalSize != null && received != totalSize) {
            throw NetworkError('incomplete-size:$received/$totalSize');
          }

          await _finalize(
            partFile,
            taskDir,
            journalFile,
            safeName,
            received,
            workRoot,
          );
          onProgress(received, totalSize ?? received, 0);
          LogService.I.info(
            LogCategory.downloads,
            'download ok: $safeName ($received B,'
            ' попытка $attempt/$_maxRetries)',
          );
          return DownloadResult(
            finalPath: '${workRoot.path}${Platform.pathSeparator}$safeName',
            sizeBytes: received,
          );
        } on PausedSignal {
          rethrow;
        } on CancelledError {
          rethrow;
        } catch (e) {
          // Ошибка потока: закрываем sink, сохраняем журнал и пробуем снова.
          try {
            await sink.flush();
            await sink.close();
          } catch (_) {}
          await DownloadJournal.save(
            journalFile,
            DownloadJournal(
              received: received,
              totalSize: totalSize ?? journal?.totalSize,
              etag: etag ?? journal?.etag,
              lastModified: lastModified ?? journal?.lastModified,
              fileName: safeName,
            ),
          );
          lastError = e;
          rethrow;
        }
      } on PausedSignal {
        rethrow;
      } on CancelledError {
        rethrow;
      } on AppError catch (e) {
        lastError = e;
        LogService.I.warn(
          LogCategory.downloads,
          'download: попытка $attempt/$_maxRetries не удалась — ${e.code}'
          ' (файл ${task.fileName})',
          e.detail,
        );
        // 403/404/квота не маскируются бесконечными повторами.
        if (e is NotFoundError ||
            e is AccessDeniedError ||
            e is PasswordRequiredError ||
            e is InvalidLinkError) {
          rethrow;
        }
        if (attempt == _maxRetries) rethrow;
        await _backoff(e, attempt);
      } catch (e) {
        lastError = e;
        LogService.I.warn(
          LogCategory.downloads,
          'download: попытка $attempt/$_maxRetries не удалась —'
          ' ${e.runtimeType} (файл ${task.fileName})',
        );
        if (attempt == _maxRetries) {
          throw NetworkError('download-failed:${e.runtimeType}');
        }
        await _backoff(e, attempt);
      }
    }
    throw NetworkError('download-failed:${lastError?.runtimeType}');
  }

  Future<void> _backoff(Object error, int attempt) async {
    var delay = Duration(milliseconds: 800 * (1 << (attempt - 1)));
    if (delay > const Duration(seconds: 30)) {
      delay = const Duration(seconds: 30);
    }
    // Учёт Retry-After (раздел 7, п. 5).
    if (error is RateLimitedError && error.retryAfter != null) {
      final ra = error.retryAfter!;
      if (ra > delay && ra < const Duration(minutes: 2)) delay = ra;
    }
    await Future<void>.delayed(delay);
  }

  Future<void> _finalize(
    File partFile,
    Directory taskDir,
    File journalFile,
    String safeName,
    int received,
    Directory workRoot,
  ) async {
    // Проверка места не нужна при переименовании внутри тома; конфликты
    // имён исключаются уникализацией.
    final finalPath = _sanitizer.uniqueName(
      safeName,
      (candidate) => File(
        '${workRoot.path}${Platform.pathSeparator}$candidate',
      ).existsSync(),
    );
    final target = File('${workRoot.path}${Platform.pathSeparator}$finalPath');
    try {
      await partFile.rename(target.path);
    } on FileSystemException {
      // Не всякое хранилище поддерживает rename (раздел 7, п. 6) — копия.
      await partFile.copy(target.path);
      await partFile.delete();
    }
    if (await journalFile.exists()) await journalFile.delete();
    try {
      await taskDir.delete(recursive: true);
    } on FileSystemException {
      // Каталог уже пуст либо занят — не критично.
    }
  }

  Future<void> _deleteDir(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // Недоступное хранилище: не падаем при отмене.
    }
  }

  /// Регистронезависимое чтение заголовка ответа.
  String? _hdr(http.StreamedResponse response, String name) {
    final headers = response.headers;
    final direct = headers[name];
    if (direct != null) return direct;
    final lower = name.toLowerCase();
    for (final key in headers.keys) {
      if (key.toLowerCase() == lower) return headers[key];
    }
    return null;
  }

  ({int start, int end, int? total})? _parseContentRange(String? value) {
    if (value == null) return null;
    final m = RegExp(
      r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    if (m == null) return null;
    final total = m.group(3);
    return (
      start: int.parse(m.group(1)!),
      end: int.parse(m.group(2)!),
      total: total == '*' ? null : int.parse(total!),
    );
  }

  int? _parseContentLength(String? value) {
    if (value == null) return null;
    return int.tryParse(value.trim());
  }
}
