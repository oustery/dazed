/// Конечный автомат возобновления загрузки (R-18, итерация «Качество кода»).
///
/// Зачем: ветвления возобновления (206/200/416) были процедурными флагами
/// внутри DownloadEngine.run(). Правила вынесены в чистые классы
/// [ResumePolicy] и [ChunkValidator] без сети и файловой системы —
/// каждое ветвление покрыто табличными тестами.
///
/// Поведение повторяет v0.1.0–v0.1.6, с одним усилением: кусок с
/// Content-Range, начинающимся не с текущей позиции записи, больше не
/// приклеивается — загрузка начинается заново (прежде рассинхрон
/// замечался только по итоговому размеру).
library;

/// Что делать с ответом на Range-запрос.
enum ResumeAction {
  /// Пишем дальше с текущей позиции (append при 206).
  resume,

  /// Склейка невозможна: truncate частичного файла и начать заново.
  restart,

  /// Файл уже полный (416 при полной записи): завершать задачу.
  complete,

  /// Статус не про возобновление (4xx/5xx): наружу как ошибка провайдера.
  rejectStatus,
}

/// Решение автомата: действие + актуальный размер файла + причина
/// (для диагностики и табличных тестов).
class ResumeDecision {
  const ResumeDecision({
    required this.action,
    required this.reason,
    this.totalSize,
  });

  final ResumeAction action;
  final String reason;
  final int? totalSize;
}

/// Вход автомата: всё, что известно после ответа сервера на Range-запрос.
/// Валидаторы журнала передаются примитивами, чтобы политика не зависела
/// от файлового слоя движка.
class ResumeInput {
  const ResumeInput({
    required this.status,
    required this.received,
    this.journalTotalSize,
    this.journalEtag,
    this.contentRange,
    this.etag,
    this.contentLength,
  });

  /// HTTP-статус ответа (206/200/416/…).
  final int status;

  /// Сколько байт уже записано в частичный файл.
  final int received;

  /// Валидаторы прошлой сессии (null — журнала не было).
  final int? journalTotalSize;
  final String? journalEtag;

  /// Распарсенный Content-Range ответа (null — заголовка нет/не разобран).
  final ({int start, int end, int? total})? contentRange;

  final String? etag;
  final int? contentLength;
}

/// Правила возобновления. Чистый класс: никакого I/O.
class ResumePolicy {
  const ResumePolicy();

  ResumeDecision decide(ResumeInput input) {
    switch (input.status) {
      case 206:
        return _onPartial(input);
      case 200:
        return _onFull(input);
      case 416:
        return _onRangeNotSatisfiable(input);
      default:
        return ResumeDecision(
          action: ResumeAction.rejectStatus,
          reason: 'download-${input.status}',
          totalSize: input.journalTotalSize,
        );
    }
  }

  /// 206 Partial Content: сервер подтвердил докачку.
  ResumeDecision _onPartial(ResumeInput input) {
    final range = input.contentRange;
    if (range == null) {
      // Content-Range отсутствует/не разобран: сравнить с чем нечего —
      // ведём себя как прежде (продолжаем, размер — из журнала).
      return ResumeDecision(
        action: ResumeAction.resume,
        reason: '206-no-content-range',
        totalSize: input.journalTotalSize,
      );
    }
    // ChunkValidator: кусок обязан начинаться ровно с позиции записи.
    if (!ChunkValidator.rangeStartMatches(input.received, range)) {
      return ResumeDecision(
        action: ResumeAction.restart,
        reason:
            'range-start-mismatch:server-${range.start}/local-${input.received}',
      );
    }
    // Несовпадение размера или ETag → инвалидируем части.
    if (range.total != null &&
        input.journalTotalSize != null &&
        input.journalTotalSize != range.total) {
      return ResumeDecision(
        action: ResumeAction.restart,
        reason:
            'size-mismatch:journal-${input.journalTotalSize}/server-${range.total}',
      );
    }
    if (input.journalEtag != null &&
        input.etag != null &&
        input.journalEtag != input.etag) {
      return ResumeDecision(
        action: ResumeAction.restart,
        reason: 'etag-mismatch',
      );
    }
    return ResumeDecision(
      action: ResumeAction.resume,
      reason: '206-verified',
      totalSize: range.total ?? input.journalTotalSize,
    );
  }

  /// 200: сервер проигнорировал Range — докачка невозможна.
  ResumeDecision _onFull(ResumeInput input) {
    if (input.received > 0) {
      return ResumeDecision(
        action: ResumeAction.restart,
        reason: 'server-ignored-range',
      );
    }
    return ResumeDecision(
      action: ResumeAction.resume,
      reason: '200-from-zero',
      totalSize: input.contentLength,
    );
  }

  /// 416 Range Not Satisfiable: либо файл уже полный, либо журнал врёт.
  ResumeDecision _onRangeNotSatisfiable(ResumeInput input) {
    if (input.journalTotalSize != null &&
        input.received == input.journalTotalSize) {
      return ResumeDecision(
        action: ResumeAction.complete,
        reason: '416-but-complete',
        totalSize: input.journalTotalSize,
      );
    }
    return ResumeDecision(
      action: ResumeAction.restart,
      reason: '416-incomplete-journal',
    );
  }
}

/// Проверка согласованности кусков (R-18): без сети и файлов.
class ChunkValidator {
  const ChunkValidator._();

  /// Кусок можно приклеивать, только если сервер отдаёт данные ровно
  /// с текущей позиции записи (или заголовка нет — проверять нечего).
  static bool rangeStartMatches(
    int received,
    ({int start, int end, int? total}) range,
  ) => range.start == received;

  /// Итоговый размер должен сойтись: больше полного — ошибка потока,
  /// меньше полного при известном total — недокачка.
  static bool finalSizeConsistent(int received, int? total) =>
      total == null || received == total;
}
