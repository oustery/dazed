import 'dart:async';
import 'dart:io';

import 'doh_resolver.dart';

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
///
/// R-17: если в настройках включён DoH ([DohGate]), имена сначала
/// резолвятся через DoH-эндпоинт; при сбое DoH или пустом ответе —
/// прозрачный фоллбек на системный DNS (сеть не может сломаться сильнее,
/// чем без DoH).
typedef ConnectIpv4FirstFactory =
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    );

/// v0.1.15: TLS — обязанность фабрики, а не HttpClient.
///
/// Корневая причина mail-edge-400 (полевые логи v0.1.10–v0.1.14, тело 400
/// из v0.1.14: «The plain HTTP request was sent to HTTPS port»):
/// dart:io HttpClient при установленной connectionFactory использует
/// сокет фабрики КАК ЕСТЬ — TLS выполняется только в дефолтной ветке
/// (SecureSocket.startConnect) и в прокси-туннеле (createProxyTunnel).
/// Наша фабрика возвращала plain-сокет (Socket.startConnect), и весь
/// HTTPS приложения уходил открытым текстом на 443. Провайдерские края
/// реагировали по-разному: nginx Облака Mail.ru отвечал стандартной
/// страницей «400 plain HTTP to HTTPS port» (HTTP-ответ, не транспортный
/// сбой — TransportFallback не переключался, клиент навсегда оставался
/// на фабрике), а GitHub/Яндекс рвали соединение (транспортный сбой,
/// фоллбек на простой клиент «самоисцелял» их). Отсюда картина полевого
/// лога: обновления работают, Облако — стабильно 400.
///
/// Фикс: для https-URI фабрика сама поднимает TLS (SecureSocket.secure
/// над plain-сокетом, SNI по имени хоста, ConnectionTask.fromSocket).
/// DoH, IPv4-first и бюджет на адрес не меняются. Для http — как прежде
/// plain. При прокси (в приложении не используется) — plain к прокси:
/// HttpClient сам поднимет TLS туннелем над сокетом фабрики.
Future<ConnectionTask<Socket>> connectIpv4First(
  Uri url,
  String? proxyHost,
  int? proxyPort,
) {
  // Приложение прокси не использует; при появлении системного прокси
  // подключаемся к нему как к обычному хосту (DoH в этот путь не
  // вмешивается — прокси сам решает, как резолвить имя).
  final host = proxyHost ?? url.host;
  final port = proxyPort ?? url.port;
  final effectivePort = (port == 0)
      ? (url.scheme.toLowerCase() == 'https' ? 443 : 80)
      : port;
  final secure = url.scheme.toLowerCase() == 'https' && proxyHost == null;
  return connectHostIpv4First(host, effectivePort, secure: secure);
}

/// Итог разрешения имени: публичные адреса в порядке подключения (IPv4
/// первыми) + метаданные источника для диагностики (R-17).
class HostAddresses {
  const HostAddresses({
    required this.public,
    required this.viaDoh,
    this.dohLabel,
    this.dohError,
    required this.systemLookup,
  });

  /// Публичные адреса (приватные диапазоны R-11 отброшены), IPv4 первыми.
  final List<InternetAddress> public;

  /// Адреса получены через DoH.
  final bool viaDoh;

  /// Метка DoH-провайдера (для строки диагностики).
  final String? dohLabel;

  /// Причина фоллбека с DoH на системный DNS (для диагностики).
  final String? dohError;

  /// Использован системный DNS.
  final bool systemLookup;
}

/// Разрешение имени: DoH (если включён) с фоллбеком на системный DNS,
/// фильтр приватных диапазонов (R-11), порядок IPv4-first.
/// Диагностика использует тот же путь, что и подключения — видно ровно то,
/// что делало приложение.
Future<HostAddresses> resolveHostAddresses(
  String host, {
  DohResolver? doh,
}) async {
  if (doh != null) {
    try {
      final answer = await doh.resolve(host);
      if (answer.addresses.isNotEmpty) {
        return HostAddresses(
          public: orderAddresses(
            answer.addresses.where((a) => !isPrivateAddress(a)).toList(),
          ),
          viaDoh: true,
          dohLabel: doh.label,
          systemLookup: false,
        );
      }
      // Пустой ответ (сеть DoH недоступна / статус != 0) — фоллбек ниже.
    } on Exception catch (e) {
      // Резолвер обещал не бросать; страховка для нестандартных клиентов.
      return _systemAsync(
        host,
        dohLabel: doh.label,
        dohError: '${e.runtimeType}',
      );
    }
    return _systemAsync(host, dohLabel: doh.label, dohError: 'empty-answer');
  }
  return _systemAsync(host);
}

/// Системный DNS: lookup может бросить SocketException — как прежде
/// (прежний код rethrow-ил его вызывающему).
Future<HostAddresses> _systemAsync(
  String host, {
  String? dohLabel,
  String? dohError,
}) async {
  final addresses = await InternetAddress.lookup(
    host,
    type: InternetAddressType.any,
  );
  // R-11: приватные адреса отбрасываются до подключения (rebinding-защита).
  final public = addresses
      .where((a) => !isPrivateAddress(a))
      .toList(growable: false);
  return HostAddresses(
    public: orderAddresses(public),
    viaDoh: false,
    dohLabel: dohLabel,
    dohError: dohError,
    systemLookup: true,
  );
}

Future<ConnectionTask<Socket>> connectHostIpv4First(
  String host,
  int port, {
  bool secure = false,
  DohResolver? doh,
  Duration addressBudget = const Duration(seconds: 8),
}) async {
  final resolved = await resolveHostAddresses(host, doh: doh);
  final addresses = resolved.public;

  if (addresses.isEmpty) {
    // Отличаем «резолвер вернул только приватные» от «DNS не ответил».
    if (resolved.viaDoh) {
      throw SocketException('DoH вернул только приватные адреса для $host');
    }
    throw SocketException('DNS не вернул публичных адресов для $host');
  }

  return connectToAddresses(
    addresses,
    port,
    secure: secure,
    // Имя для SNI: без него CDN провайдеров отдаёт сертификат «не того»
    // хоста и проверка завершается отказом.
    tlsHost: secure ? host : null,
    addressBudget: addressBudget,
  );
}

/// Подключение по готовому списку адресов с бюджетом на каждый
/// (облегчённый Happy Eyeballs). Виден тестам напрямую.
Future<ConnectionTask<Socket>> connectToAddresses(
  List<InternetAddress> addresses,
  int port, {
  bool secure = false,
  String? tlsHost,
  Duration addressBudget = const Duration(seconds: 8),
}) async {
  // v0.1.15: TLS — обязанность фабрики. HttpClient при внешней
  // connectionFactory использует сокет КАК ЕСТЬ: TLS выполняется только
  // в дефолтной ветке (SecureSocket.startConnect) и в прокси-туннеле.
  // Прежняя фабрика возвращала raw-сокет, и весь https приложения шёл
  // открытым текстом на 443 (полевой лог v0.1.14: «The plain HTTP
  // request was sent to HTTPS port»). Теперь: plain-подключение по
  // нашему порядку адресов (DoH, IPv4-first, бюджет), затем
  // SecureSocket.secure с host-именем для SNI; результат упакован в
  // ConnectionTask.fromSocket (публичный API SDK для фабрик).
  Object? lastError;
  for (final address in addresses) {
    final task = await Socket.startConnect(address, port);
    Socket? plain;
    try {
      plain = await task.socket.timeout(addressBudget);
      if (!secure) return task;
      final secureSocket = await SecureSocket.secure(
        plain,
        host: tlsHost,
      ).timeout(addressBudget);
      return ConnectionTask.fromSocket(Future.value(secureSocket), task.cancel);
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
    } on TlsException catch (e) {
      // Отказ TLS-рукопожатия на этом адресе (SNI/сертификат) —
      // к следующему адресу; полный текст попадёт в диагностику.
      lastError = e;
    }
  }
  throw lastError ?? SocketException('не удалось подключиться');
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
