import 'dart:convert';

import '../../../core/errors/app_error.dart';
import '../../../core/network/app_http.dart';

/// HTTP-шов к API Mega (g.api.mega.co.nz) — фидбек 2026-12-10, п.6.
/// Выделен классом, чтобы тесты подменяли транспорт (фейковый MegaApi)
/// без сети. Endpoint доступен из песочницы (проба 2026-12-10: HTTP 200,
/// код ошибки [-2] на несуществующий handle — протокол отвечает).
class MegaApi {
  MegaApi({AppHttpClient? client}) : _client = client ?? _makeClient();

  final AppHttpClient _client;

  static const String _endpoint = 'https://g.api.mega.co.nz/cs';

  static AppHttpClient _makeClient() => AppHttpClient(
    hostValidator: (uri) {
      if (uri.scheme.toLowerCase() != 'https') return false;
      final host = uri.host.toLowerCase();
      return host == 'g.api.mega.co.nz' || host.endsWith('.mega.nz');
    },
  );

  int _sequence = 0;

  /// Выполнить команду API: тело — JSON-массив из одной команды.
  /// Ответ — массив [код_ошибки] или [0, {payload}].
  Future<Map<String, dynamic>> command(Map<String, dynamic> action) async {
    final uri = Uri.parse('$_endpoint?id=$_sequence');
    _sequence++;
    final response = await _client.postJson(uri, [action]);
    if (response.status != 200) {
      throw errorFromHttpStatus(response.status, providerDetail: 'mega-api');
    }
    final decoded = jsonDecode(response.bodyText);
    if (decoded is! List || decoded.isEmpty) {
      throw const ProviderChangedError('mega-response-shape');
    }
    final first = decoded.first;
    if (first is int) {
      // Коды ошибок Mega (спецификация API): маппинг на типизированные
      // ошибки приложения — пользовательские сообщения уже локализованы.
      if (first == -9 || first == -2) {
        throw const NotFoundError('mega-not-found');
      }
      if (first == -3 || first == -5) {
        throw const NetworkError('mega-temporarily-unavailable');
      }
      if (first == -4 || first == -16) {
        throw const RateLimitedError('mega-limited');
      }
      throw const ProviderChangedError('mega-error');
    }
    if (first is! Map<String, dynamic>) {
      throw const ProviderChangedError('mega-response-shape');
    }
    return first;
  }

  /// Метаданные файла: a:'g', p:{handle} — размер и зашифрованные атрибуты.
  Future<MegaFileMeta> fileMeta(String handle) async {
    final payload = await command({
      'a': 'g',
      'p': {'handle': handle},
    });
    final at = payload['at'] as String?;
    final size = payload['s'];
    if (at == null || size is! int) {
      throw const ProviderChangedError('mega-meta-shape');
    }
    return MegaFileMeta(sizeBytes: size, at: at);
  }

  /// Временный URL содержимого: a:'g', g:1.
  Future<String> downloadUrl(String handle) async {
    final payload = await command({
      'a': 'g',
      'g': 1,
      'p': {'handle': handle},
    });
    final url = payload['url'] as String?;
    if (url == null || url.isEmpty) {
      throw const ProviderChangedError('mega-url-shape');
    }
    return url;
  }

  void close() => _client.close();
}

/// Метаданные файла Mega.
class MegaFileMeta {
  const MegaFileMeta({required this.sizeBytes, required this.at});

  final int sizeBytes;

  /// Зашифрованные атрибуты (base64): имя файла внутри.
  final String at;
}
