import 'package:http/http.dart' as http;

import '../errors/app_error.dart';

/// Фоллбек транспорта (R-09, итерация «Качество кода»): выделен из
/// AppHttpClient как самостоятельная стратегия с собственными тестами.
///
/// Логика без изменений с v0.1.4: при транспортном сбое фабричного клиента
/// выполняется ровно одна повторная попытка простым клиентом (без фабрики
/// подключений); если простой дошёл до ответа — «фабрика вредит» на этом
/// устройстве, все дальнейшие запросы сразу идут без неё. Белые списки и
/// проверка редиректов не меняются — меняется только способ открыть TCP.
class TransportFallback {
  bool _plainPreferred = false;

  /// Простые клиент используется сразу (после подтверждённого сбоя фабрики).
  bool get plainPreferred => _plainPreferred;

  void reset() => _plainPreferred = false;

  /// Транспортная ошибка — та, при которой имеет смысл простая попытка:
  /// сетевая обёртка «transport: …» или чистый таймаут. HTTP-статусы,
  /// запрещённые хосты и ошибки API сюда не попадают.
  static bool isTransportish(NetworkError e) {
    final detail = e.detail ?? '';
    return detail.startsWith('transport:') || detail == 'timeout';
  }

  /// [withPrimary] — попытка основным (фабричным) клиентом,
  /// [withPlain] — попытка простым клиентом.
  Future<http.StreamedResponse> send({
    required Future<http.StreamedResponse> Function() withPrimary,
    required Future<http.StreamedResponse> Function() withPlain,
  }) async {
    if (_plainPreferred) {
      return withPlain();
    }
    try {
      return await withPrimary();
    } on NetworkError catch (e) {
      if (!isTransportish(e)) rethrow;
      final plainResponse = await withPlain();
      // Простой клиент дошёл — запоминаем: фабрика вредит на устройстве.
      _plainPreferred = true;
      return plainResponse;
    }
  }
}
