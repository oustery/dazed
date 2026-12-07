import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// R-17 (итерация «Продукт и совместимость»): опциональный DoH-резолвер.
///
/// Зачем: при сломанном или подменённом системном DNS пользователь не мог
/// помочь себе сам — диагностика лишь фиксировала проблему. Теперь в
/// настройках включается DNS-over-HTTPS (Cloudflare или Google, либо
/// собственный эндпоинт): имена резолвятся по HTTPS к известному серверу,
/// системный DNS остаётся фоллбеком. Источник адресов виден в диагностике.
///
/// Безопасность (раздел 8 плана): эндпоинт — только HTTPS; встроенные
/// пресеты используют IP-литералы (1.1.1.1, 8.8.8.8), поэтому для самого
/// DoH-запроса bootstrap-DNS не нужен вовсе. Ответ DoH — это адреса
/// назначения, они проходят существующую проверку приватных диапазонов
/// (R-11) в connect_factory до открытия TCP. TLS валидируется как прежде.

/// Выбор DoH-провайдера в настройках.
enum DohPreset {
  /// Системный DNS (DoH выключен).
  off,

  /// Cloudflare DNS JSON API (RFC 8484-совместимый JSON-профиль).
  cloudflare,

  /// Google DNS JSON API.
  google,

  /// Собственный эндпоинт (https URL в настройках).
  custom,
}

/// Готовый эндпоинт пресета. IP-литералы: сертификаты Cloudflare и Google
/// содержат SAN с этими адресами, bootstrap-DNS не требуется.
Uri dohEndpointFor(DohPreset preset, {String? customUrl}) => switch (preset) {
  DohPreset.cloudflare => Uri.parse('https://1.1.1.1/dns-query'),
  DohPreset.google => Uri.parse('https://8.8.8.8/resolve'),
  DohPreset.custom => Uri.parse(
    (customUrl != null && customUrl.trim().isNotEmpty)
        ? customUrl.trim()
        : 'https://invalid.invalid/dns-query',
  ),
  DohPreset.off => throw StateError('DoH выключен'),
};

/// Человекочитаемое имя пресета для диагностики.
String dohLabelFor(DohPreset preset, {String? customUrl}) => switch (preset) {
  DohPreset.cloudflare => 'Cloudflare',
  DohPreset.google => 'Google',
  DohPreset.custom =>
    (customUrl?.trim().isNotEmpty ?? false)
        ? Uri.tryParse(customUrl!.trim())?.host ?? customUrl
        : 'custom',
  DohPreset.off => 'off',
};

/// Валидность пользовательского эндпоинта: только https и непустой хост.
/// http запрещён политикой проекта — запрос с именами не должен идти
/// открытым текстом.
bool isValidDohUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  return uri.scheme == 'https' && uri.host.isNotEmpty;
}

/// Результат одного разрешения имени.
class DohAnswer {
  const DohAnswer({
    required this.addresses,
    required this.ttl,
    this.fromCache = false,
  });

  /// Адреса из ответа DoH (и A, и AAAA, без фильтрации приватных —
  /// фильтр R-11 выполняет connect_factory перед подключением).
  final List<InternetAddress> addresses;

  /// Время жизни записи из ответа сервера (скlamp 60 с … 24 ч).
  final Duration ttl;

  /// Ответ отдан из локального кеша (не сетевой запрос).
  final bool fromCache;

  static const empty = DohAnswer(addresses: [], ttl: Duration(seconds: 60));
}

/// Строка ответа DNS (RFC 8484 JSON): тип 1 — A, тип 28 — AAAA.
const int _typeA = 1;
const int _typeAaaa = 28;

/// DoH-резолвер с TTL-кешем. Все сбои (сеть, таймаут, неожиданный формат,
/// статус != 0) приводят к пустому ответу — вызывающий код обязан уметь
/// фоллбек на системный DNS; резолвер не бросает исключений.
class DohResolver {
  DohResolver({
    required this.endpoint,
    required this.label,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 6),
    this.maxEntries = 256,
  }) : _client = client ?? _defaultClient();

  /// DoH-эндпоинт (JSON API): запрос = endpoint + name/type.
  final Uri endpoint;
  final String label;
  final Duration requestTimeout;
  final int maxEntries;

  final http.Client _client;
  final Map<String, _CachedAnswer> _cache = {};

  static http.Client _defaultClient() {
    final inner = HttpClient()
      ..idleTimeout = const Duration(seconds: 30)
      ..connectionTimeout = const Duration(seconds: 6);
    return IOClient(inner);
  }

  /// Разрешить имя. Никогда не бросает — при любой проблеме пустой ответ.
  Future<DohAnswer> resolve(String host) async {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return DohAnswer.empty;

    final cached = _cache[normalized];
    if (cached != null && !cached.isExpired) {
      return DohAnswer(
        addresses: cached.addresses,
        ttl: cached.ttl,
        fromCache: true,
      );
    }

    // A и AAAA параллельно; отказ одного типа (например, нет AAAA при
    // NOERROR с пустым Answer) не мешает другому.
    final results = await Future.wait([
      _query(normalized, _typeA),
      _query(normalized, _typeAaaa),
    ]);
    final addresses = <InternetAddress>[];
    final ids = <String>{};
    int? ttlSeconds;
    for (final r in results) {
      if (r == null) continue;
      final (recordAddresses, recordTtl) = r;
      if (ttlSeconds == null || recordTtl < ttlSeconds) ttlSeconds = recordTtl;
      for (final a in recordAddresses) {
        if (ids.add(a.address)) addresses.add(a);
      }
    }
    if (addresses.isEmpty) return DohAnswer.empty;
    final ttl = _clampTtl(Duration(seconds: ttlSeconds ?? 60));
    _remember(normalized, addresses, ttl);
    return DohAnswer(addresses: addresses, ttl: ttl);
  }

  Future<void> close() async => _client.close();

  /// Один DoH-запрос типа T: (адреса, ttl) или null при сбое/статусе != 0.
  Future<(List<InternetAddress>, int)?> _query(String host, int type) async {
    final uri = endpoint.replace(
      queryParameters: <String, String>{'name': host, 'type': '$type'},
    );
    final Map<String, dynamic> decoded;
    try {
      final response = await _client
          .get(uri, headers: const {'accept': 'application/json'})
          .timeout(requestTimeout);
      if (response.statusCode != 200) return null;
      final value = jsonDecode(response.body);
      if (value is! Map<String, dynamic>) return null;
      decoded = value;
    } on FormatException {
      return null;
    } on Exception {
      return null;
    }

    final status = decoded['Status'];
    if (status is! int || status != 0) return null;
    final answer = decoded['Answer'];
    if (answer is! List) return null;

    final addresses = <InternetAddress>[];
    int? ttl;
    for (final entry in answer) {
      if (entry is! Map<String, dynamic>) continue;
      final recordType = entry['type'];
      if (recordType is! int ||
          (recordType != _typeA && recordType != _typeAaaa)) {
        continue;
      }
      final data = entry['data'];
      if (data is! String) continue;
      final address = InternetAddress.tryParse(data.trim());
      if (address == null) continue;
      addresses.add(address);
      final recordTtl = entry['TTL'];
      if (recordTtl is int && (ttl == null || recordTtl < ttl)) ttl = recordTtl;
    }
    if (addresses.isEmpty) return null;
    return (addresses, ttl ?? 60);
  }

  void _remember(String host, List<InternetAddress> addresses, Duration ttl) {
    _cache[host] = _CachedAnswer(addresses, ttl, DateTime.now());
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  static Duration _clampTtl(Duration ttl) {
    if (ttl < const Duration(seconds: 60)) return const Duration(seconds: 60);
    if (ttl > const Duration(hours: 24)) return const Duration(hours: 24);
    return ttl;
  }
}

class _CachedAnswer {
  const _CachedAnswer(this.addresses, this.ttl, this.at);

  final List<InternetAddress> addresses;
  final Duration ttl;
  final DateTime at;

  bool get isExpired => DateTime.now().difference(at) > ttl;
}

/// Точка включения DoH для сети приложения (глобальная, как реестр
/// провайдеров): выставляется из настроек при старте и при смене пресета.
/// null — системный DNS.
class DohGate {
  DohGate._();

  static DohResolver? _resolver;

  /// Активный резолвер или null (DoH выключен).
  static DohResolver? get resolver => _resolver;
  static bool get enabled => _resolver != null;

  static String? get label => _resolver?.label;

  /// Применить настройки: собрать резолвер пресета или выключить DoH.
  /// Невалидный custom-URL выключает DoH (настройки не должны уметь
  /// сломать сеть сильнее системного DNS — фоллбек остаётся всегда).
  static void apply(
    DohPreset preset, {
    String? customUrl,
    http.Client? client,
  }) {
    _resolver?.close();
    _resolver = null;
    switch (preset) {
      case DohPreset.off:
        break;
      case DohPreset.cloudflare || DohPreset.google:
        _resolver = DohResolver(
          endpoint: dohEndpointFor(preset),
          label: dohLabelFor(preset),
          client: client,
        );
      case DohPreset.custom:
        final url = customUrl?.trim() ?? '';
        if (!isValidDohUrl(url)) break;
        _resolver = DohResolver(
          endpoint: dohEndpointFor(DohPreset.custom, customUrl: url),
          label: dohLabelFor(DohPreset.custom, customUrl: url),
          client: client,
        );
    }
  }
}
