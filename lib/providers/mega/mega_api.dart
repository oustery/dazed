import 'dart:convert';

import '../../../core/errors/app_error.dart';
import '../../../core/network/app_http.dart';

/// HTTP-шов к API Mega (g.api.mega.co.nz) — v0.1.30 (Mega v2).
///
/// Схемы команд сверены с официальным клиентом и проверены на реальных
/// публичных ссылках (прототип 2026-12-11):
/// - метаданные файла: a:'g', p — СТРОКА-хендл (v1 передавала объект —
///   протокол это отбрасывал с EARGS), ssl:2 → CDN *.storage.mega.nz;
/// - листинг публичной папки: a:'f', c:1, ca:1, r:1 + query n=<хендл
///   папки>;
/// - выдача файла из папки: a:'g', g:1, n:<хендл узла> + query
///   n=<хендл папки>.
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
  /// [queryN] — параметр n= в query (публичный хендл папки).
  /// Ответ — [код_ошибки] или [0, {payload}].
  Future<Map<String, dynamic>> command(
    Map<String, dynamic> action, {
    String? queryN,
  }) async {
    final suffix = queryN == null ? '' : '&n=$queryN';
    final uri = Uri.parse('$_endpoint?id=$_sequence$suffix');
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

  /// Метаданные файла: a:'g', p:<хендл-строка> — размер и зашифрованные
  /// атрибуты.
  Future<MegaFileMeta> fileMeta(String handle) async {
    final payload = await command({'a': 'g', 'p': handle, 'ssl': 2});
    final at = payload['at'] as String?;
    final size = payload['s'];
    if (at == null || size is! int) {
      throw const ProviderChangedError('mega-meta-shape');
    }
    return MegaFileMeta(sizeBytes: size, at: at);
  }

  /// Временный URL содержимого корневого файла: a:'g', g:1, p:<хендл>.
  Future<String> downloadUrl(String handle) async {
    final payload = await command({'a': 'g', 'g': 1, 'p': handle, 'ssl': 2});
    return _urlFrom(payload);
  }

  /// Листинг публичной папки: a:'f', c:1, ca:1, r:1, query n=<хендл
  /// папки>. Возвращает дерево узлов (r:1 — рекурсивно).
  Future<List<MegaNode>> folderListing(String folderHandle) async {
    final payload = await command({
      'a': 'f',
      'c': 1,
      'ca': 1,
      'r': 1,
    }, queryN: folderHandle);
    final nodes = payload['f'];
    if (nodes is! List) {
      throw const ProviderChangedError('mega-listing-shape');
    }
    final result = <MegaNode>[];
    for (final raw in nodes) {
      if (raw is! Map<String, dynamic>) continue;
      final handle = raw['h'] as String?;
      final kind = raw['t'];
      if (handle == null || kind is! int) continue;
      // t: 0 файл, 1 папка, 2/3/4 — системные корни (пропускаем).
      if (kind != 0 && kind != 1) continue;
      final k = raw['k'] as String?;
      // k: '<владелец>:<ключ>'; у корня шаринга ключа может не быть.
      final keyPart = k == null || !k.contains(':') ? null : k.split(':')[1];
      result.add(
        MegaNode(
          handle: handle,
          isFile: kind == 0,
          parent: raw['p'] as String?,
          sizeBytes: raw['s'] is int ? raw['s'] as int : null,
          modified: raw['ts'] is int
              ? DateTime.fromMillisecondsSinceEpoch((raw['ts'] as int) * 1000)
              : null,
          keyB64: keyPart,
          attrB64: raw['a'] as String?,
        ),
      );
    }
    return result;
  }

  /// Временный URL файла из публичной папки: a:'g', g:1, n:<хендл
  /// узла>, query n=<хендл папки>.
  Future<String> folderFileUrl(String nodeHandle, String folderHandle) async {
    final payload = await command({
      'a': 'g',
      'g': 1,
      'n': nodeHandle,
      'ssl': 2,
    }, queryN: folderHandle);
    return _urlFrom(payload);
  }

  String _urlFrom(Map<String, dynamic> payload) {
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

/// Узел публичной папки (файл или папка).
class MegaNode {
  const MegaNode({
    required this.handle,
    required this.isFile,
    required this.parent,
    required this.sizeBytes,
    required this.modified,
    required this.keyB64,
    required this.attrB64,
  });

  final String handle;
  final bool isFile;
  final String? parent;
  final int? sizeBytes;
  final DateTime? modified;

  /// Зашифрованный ключ узла (base64url; расшифровывается share-ключом).
  final String? keyB64;

  /// Зашифрованные атрибуты (base64url; имя внутри).
  final String? attrB64;
}
