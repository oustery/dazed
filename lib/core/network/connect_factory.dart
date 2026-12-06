import 'dart:async';
import 'dart:io';

/// Подключение с приоритетом IPv4 и ограничением бюджета на адрес.
///
/// Почему: dart:io перебирает DNS-адреса в порядке ответа и не ограничивает
/// одну попытку подключения. На мобильных сетях «молча» отброшенный IPv6-хоп
/// провайдера (замечено у Облака Mail.ru, раздел 2 плана: «IPv6-соединения
/// иногда сбрасываются») подвешивал запрос до общего таймаута — сеть
/// работала, а приложение показывало «Проблема с сетью».
///
/// IPv4-first с бюджетом на адрес (облегчённый Happy Eyeballs): рабочая
/// ветка подключается первой, зависшая попытка отменяется и не блокирует
/// остальные адреса. TLS-рукопожатие выполняет HttpClient — проверка
/// сертификатов и SNI не затрагиваются (требование безопасности, раздел 8).
typedef ConnectIpv4FirstFactory =
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    );

Future<ConnectionTask<Socket>> connectIpv4First(
  Uri url,
  String? proxyHost,
  int? proxyPort,
) {
  // Приложение прокси не использует; при появлении системного прокси
  // подключаемся к нему как к обычному хосту.
  final host = proxyHost ?? url.host;
  final port = proxyPort ?? url.port;
  final effectivePort = (port == 0)
      ? (url.scheme.toLowerCase() == 'https' ? 443 : 80)
      : port;
  return connectHostIpv4First(host, effectivePort);
}

Future<ConnectionTask<Socket>> connectHostIpv4First(
  String host,
  int port, {
  Duration addressBudget = const Duration(seconds: 8),
}) async {
  final List<InternetAddress> addresses;
  try {
    addresses = await InternetAddress.lookup(
      host,
      type: InternetAddressType.any,
    );
  } on SocketException {
    rethrow;
  }

  final ordered = orderAddresses(addresses);
  if (ordered.isEmpty) {
    throw SocketException('DNS не вернул адресов для $host');
  }

  Object? lastError;
  for (final address in ordered) {
    // startConnect возвращает Future с задачей подключения.
    final task = await Socket.startConnect(address, port);
    try {
      await task.socket.timeout(addressBudget);
      // Подключение установлено: отдаём задачу как есть — HttpClient
      // дождётся того же сокета и сам выполнит TLS для https.
      return task;
    } on TimeoutException {
      task.cancel();
      lastError = SocketException(
        'таймаут подключения к ${address.address}:$port',
        address: address,
        port: port,
      );
    } on SocketException catch (e) {
      // Отказ конкретного адреса (RST/unreachable) — пробуем следующий.
      lastError = e;
    }
  }
  throw lastError ?? SocketException('не удалось подключиться к $host:$port');
}

/// IPv4-адреса идут первыми: на мобильных сетях IPv6 чаще отбрасывается
/// провайдерами, и зависшая попытка не должна блокировать рабочую ветку.
/// Виден тестам (test/network/connect_factory_test.dart).
List<InternetAddress> orderAddresses(List<InternetAddress> addresses) {
  final v4 = addresses
      .where((a) => a.type == InternetAddressType.IPv4)
      .toList(growable: false);
  final v6 = addresses
      .where((a) => a.type == InternetAddressType.IPv6)
      .toList(growable: false);
  return [...v4, ...v6];
}
