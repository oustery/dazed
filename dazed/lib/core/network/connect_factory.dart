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

  // R-11: резолвнутые приватные адреса отбрасываются до подключения.
  // Строка хоста фильтруется в UrlGuard, но подменённый DNS-ответ
  // (rebinding) может вернуть 127.0.0.1 или 10.0.0.0/8 для легального
  // имени. HTTPS-сертификат такую подмену ловит не всегда (IP в SAN,
  // пользовательское подтверждение) — закрываем на уровне соединения.
  final public = addresses
      .where((a) => !isPrivateAddress(a))
      .toList(growable: false);
  if (public.isEmpty) {
    throw SocketException('DNS вернул только приватные адреса для $host');
  }

  final ordered = orderAddresses(public);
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

/// Приватные и зарезервированные адреса (R-11): loopback, link-local,
/// RFC1918 (10/8, 172.16/12, 192.168/16), CGNAT 100.64/10, «any» 0.0.0.0,
/// IPv6 ::1, fe80::/10, fc00::/7. Публичный CDN провайдера никогда не
/// отвечает из этих диапазонов — встреченный адрес означает подмену DNS.
/// Виден тестам (test/network/connect_factory_test.dart).
bool isPrivateAddress(InternetAddress a) {
  if (a.isLoopback || a.isLinkLocal) return true;
  // «Любой адрес» (0.0.0.0 / ::) — валидный маршрут назначения отсутствует.
  if (a.address == '0.0.0.0' || a.address == '::') return true;
  if (a.type == InternetAddressType.IPv4) return _isPrivateV4(a.address);
  if (a.type == InternetAddressType.IPv6) {
    final lower = a.address.toLowerCase();
    // fe80::/10 целиком: dart:io isLinkLocal покрывает только fe80::/64,
    // а link-local блок простирается до febf::. Плюс fc00::/7 — ULA.
    return lower.startsWith('fe8') ||
        lower.startsWith('fe9') ||
        lower.startsWith('fea') ||
        lower.startsWith('feb') ||
        lower.startsWith('fc') ||
        lower.startsWith('fd');
  }
  return false;
}

bool _isPrivateV4(String addr) {
  final parts = addr.split('.');
  if (parts.length != 4) return true;
  final octets = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255) return true;
    octets.add(v);
  }
  final a = octets[0], b = octets[1];
  return a == 0 ||
      a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254) ||
      (a == 100 && b >= 64 && b <= 127);
}
