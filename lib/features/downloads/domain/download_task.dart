/// Статусы очереди загрузок (раздел 3 плана).
enum DownloadStatus {
  queued,
  waitingWifi,
  running,
  paused,
  completed,
  failed,
  cancelled,
}

/// Задача загрузки. Хранится локально; идентификаторы и URL источника
/// не покидают устройство.
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.sourceId,
    required this.providerName,
    required this.sourceUrl,
    required this.identity,
    required this.fileName,
    required this.status,
    required this.receivedBytes,
    this.totalBytes,
    this.speedBytesPerSec = 0,
    this.errorCode,
    this.createdAt,
    this.completedAt,
    this.finalPath,
    this.resumable = false,
  });

  final String id;
  final String sourceId;

  /// Имя провайдера для подбора адаптера при возобновлении.
  final String providerName;

  /// Публичная ссылка источника — секрет доступа, нужен для повторного
  /// разрешения временного URL. Не логируется и не экспортируется.
  final String sourceUrl;

  /// Идентификатор элемента у провайдера (путь/weblink); пусто для корневого файла.
  final String identity;
  final String fileName;
  final DownloadStatus status;
  final int receivedBytes;
  final int? totalBytes;
  final int speedBytesPerSec;
  final String? errorCode;
  final DateTime? createdAt;
  final DateTime? completedAt;

  /// Путь к готовому файлу (только для completed).
  final String? finalPath;

  /// Подтверждённая на практике возможность докачки (206).
  final bool resumable;

  DownloadTask copyWith({
    DownloadStatus? status,
    int? receivedBytes,
    Object? totalBytes = _keep,
    int? speedBytesPerSec,
    Object? errorCode = _keep,
    DateTime? completedAt,
    String? finalPath,
    bool? resumable,
  }) => DownloadTask(
    id: id,
    sourceId: sourceId,
    providerName: providerName,
    sourceUrl: sourceUrl,
    identity: identity,
    fileName: fileName,
    status: status ?? this.status,
    receivedBytes: receivedBytes ?? this.receivedBytes,
    totalBytes: totalBytes == _keep ? this.totalBytes : totalBytes as int?,
    speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
    errorCode: errorCode == _keep ? this.errorCode : errorCode as String?,
    createdAt: createdAt,
    completedAt: completedAt ?? this.completedAt,
    finalPath: finalPath ?? this.finalPath,
    resumable: resumable ?? this.resumable,
  );

  static const Object _keep = Object();

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourceId': sourceId,
    'providerName': providerName,
    'sourceUrl': sourceUrl,
    'identity': identity,
    'fileName': fileName,
    'status': status.name,
    'receivedBytes': receivedBytes,
    if (totalBytes != null) 'totalBytes': totalBytes,
    if (errorCode != null) 'errorCode': errorCode,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    if (completedAt != null) 'completedAt': completedAt!.toIso8601String(),
    if (finalPath != null) 'finalPath': finalPath,
    'resumable': resumable,
  };

  static DownloadTask fromJson(Map<String, dynamic> json) {
    final statusName = json['status'] as String? ?? 'queued';
    // Активные статусы сохраняются как есть (BUG-002): build()
    // DownloadsController возвращает running в очередь, queued/waitingWifi
    // подхватывает _pump() — очередь автоматически возобновляется после
    // перезапуска процесса, журнал докачивает с места обрыва. Неизвестное
    // имя статуса — fail-safe в paused.
    final status = DownloadStatus.values
        .where((v) => v.name == statusName)
        .firstOrNull;
    final restored = switch (status) {
      null => DownloadStatus.paused,
      DownloadStatus v => v,
    };
    return DownloadTask(
      id: json['id'] as String,
      sourceId: json['sourceId'] as String,
      providerName: json['providerName'] as String? ?? '',
      sourceUrl: json['sourceUrl'] as String? ?? '',
      identity: json['identity'] as String? ?? '',
      fileName: json['fileName'] as String? ?? 'file',
      status: restored,
      receivedBytes: json['receivedBytes'] as int? ?? 0,
      totalBytes: json['totalBytes'] as int?,
      errorCode: json['errorCode'] as String?,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'] as String)
          : null,
      finalPath: json['finalPath'] as String?,
      resumable: json['resumable'] as bool? ?? false,
    );
  }
}

/// Волна 2 (аудит): остаток времени скачивания в секундах по текущей
/// скорости; null — размер неизвестен или скорость нулевая/отрицательная.
/// Чистая функция — тестируется напрямую.
int? etaSeconds(int receivedBytes, int? totalBytes, int speedBytesPerSec) {
  if (totalBytes == null || totalBytes <= receivedBytes) return null;
  if (speedBytesPerSec <= 0) return null;
  return ((totalBytes - receivedBytes) / speedBytesPerSec).ceil();
}
