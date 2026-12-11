/// Прогресс скачивания APK обновления (фидбек 2026-12-11): доля, процент,
/// скорость по скользящему окну и оценка оставшегося времени. Чистая
/// логика без UI — троттлинг обновлений не даёт перестраивать диалог на
/// каждый сетевой чанк.
library;

/// Снимок прогресса для UI диалога загрузки.
class DownloadProgress {
  const DownloadProgress({
    required this.received,
    required this.total,
    this.bytesPerSecond,
    this.etaSeconds,
  });

  final int received;
  final int? total;

  /// Скорость по окну наблюдения, байт/с; null — ещё нет двух сэмплов.
  final double? bytesPerSecond;

  /// Оценка оставшегося времени, с; null — нет размера или скорости.
  final double? etaSeconds;

  /// Доля 0..1; null — размер неизвестен (неопределённый бар).
  double? get fraction =>
      total == null || total! <= 0 ? null : (received / total!).clamp(0.0, 1.0);

  /// Процент целым числом; null — нет размера.
  int? get percent => fraction == null ? null : (fraction! * 100).round();
}

class _Sample {
  const _Sample(this.time, this.received);

  final DateTime time;
  final int received;
}

/// Накопитель прогресса: обновление UI не чаще [minInterval], скорость —
/// разность полученного за окно [window] (фидбек: «подробный прогресс»).
class DownloadProgressTracker {
  DownloadProgressTracker({
    this.window = const Duration(seconds: 3),
    this.minInterval = const Duration(milliseconds: 100),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Duration window;
  final Duration minInterval;
  final DateTime Function() _now;

  final List<_Sample> _samples = [];
  DateTime? _lastEmit;

  /// Новый сэмпл: [DownloadProgress] для UI либо null, если обновление
  /// подавлено троттлингом (сэмпл всё равно учитывается в скорости).
  DownloadProgress? update(int received, int? total) {
    final t = _now();
    _samples.add(_Sample(t, received));
    while (_samples.length > 1 && t.difference(_samples.first.time) > window) {
      _samples.removeAt(0);
    }
    final last = _lastEmit;
    if (last != null && t.difference(last) < minInterval) return null;
    _lastEmit = t;

    final first = _samples.first;
    final dtMs = t.difference(first.time).inMilliseconds;
    double? speed;
    if (dtMs > 0 && _samples.length > 1) {
      speed = (received - first.received) * 1000 / dtMs;
    }
    double? eta;
    if (total != null && total > received && speed != null && speed > 0) {
      eta = (total - received) / speed;
    }
    return DownloadProgress(
      received: received,
      total: total,
      bytesPerSecond: speed,
      etaSeconds: eta,
    );
  }
}

/// Форматирование ETA строкой вида «2 мин 30 с»: минуты показываются
/// без секунд, часы — без минут (шум цифр не нужен).
String formatEtaSeconds(
  double? seconds, {
  required String sec,
  required String min,
  required String hour,
}) {
  if (seconds == null || seconds <= 0 || seconds.isInfinite) return '';
  final total = seconds.round();
  if (total < 60) return '$total $sec';
  final m = (total / 60).round();
  if (m < 60) return '$m $min';
  final h = m ~/ 60;
  return '$h $hour';
}
