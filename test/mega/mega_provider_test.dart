import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:http/http.dart' as http;
import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/cancellation.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/mega/mega_api.dart';
import 'package:dazed/providers/mega/mega_crypto.dart';
import 'package:dazed/providers/mega/mega_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// Фидбек 2026-12-10 (п.6): Mega.nz v1 — файловые ссылки.
/// Крипто-схема проверяется round-trip (собственная реализация);
/// транспорт — фейковый MegaApi. Живая проверка на реальной ссылке
/// — NEEDS_DEVICE (см. документацию MegaCrypto).

const _handle = 'AbCd1234';

// 16 байт ключа → 22 символа base64url без padding.
final Uint8List _keyBytes = Uint8List.fromList(List.generate(16, (i) => i + 1));
final String _keyFragment = base64Url
    .encode(_keyBytes)
    .replaceAll('=', '')
    .replaceAll('+', '-')
    .replaceAll('/', '_');

final _link = 'https://mega.nz/file/$_handle#$_keyFragment';

class _FakeMegaApi extends MegaApi {
  _FakeMegaApi({required this.meta, required this.download});

  /// Ответ на команду метаданных (a:'g' без g:1).
  final Map<String, dynamic> meta;

  /// Ответ на команду URL (a:'g', g:1).
  final Map<String, dynamic> download;
  final List<Map<String, dynamic>> commands = [];

  @override
  Future<Map<String, dynamic>> command(Map<String, dynamic> action) async {
    commands.add(action);
    return action['g'] == 1 ? download : meta;
  }
}

Future<MegaApi> _metaApi() async => _FakeMegaApi(
  meta: {
    's': 123456,
    'at': await MegaCrypto.encryptAttributes(
      key: _keyBytes,
      iv: _keyBytes,
      json: '{"n": "Видео с облака.mp4"}',
    ),
  },
  download: const {},
);

Future<MegaApi> _urlApi() async => _FakeMegaApi(
  meta: {
    's': 123456,
    'at': await MegaCrypto.encryptAttributes(
      key: _keyBytes,
      iv: _keyBytes,
      json: '{"n": "Видео с облака.mp4"}',
    ),
  },
  download: {
    'g': 1,
    'url': 'https://gfs301.storage.mega.nz/file/xyz',
    's': 123456,
  },
);

void main() {
  test('гвард: файловая ссылка Mega распознаётся с ключом', () {
    const guard = UrlGuard();
    final target = guard.detect(_link);
    expect(target, isNotNull);
    expect(target!.provider, ProviderId.mega);
    expect(target.kind, LinkKind.file);
    expect(target.publicId, '$_handle#$_keyFragment');
  });

  test('гвард: папки Mega не распознаются (v1)', () {
    const guard = UrlGuard();
    expect(
      guard.detect('https://mega.nz/folder/AbCd1234#$_keyFragment/O0MCTZ6a'),
      isNull,
    );
    expect(guard.detect('https://mega.nz/file/AbCd1234#short'), isNull);
    expect(guard.detect('https://mega.nz/file/AbCd1234'), isNull);
  });

  test('MegaCrypto.parseKey: 22 символа → 16 байт, IV = ключ', () {
    final parsed = MegaCrypto.parseKey(_keyFragment);
    expect(parsed, isNotNull);
    expect(parsed!.key.length, 16);
    expect(parsed.iv.length, 16);
    expect(parsed.iv, parsed.key);
    expect(MegaCrypto.parseKey('short'), isNull);
    expect(MegaCrypto.parseKey('!!invalid!!'), isNull);
  });

  test('MegaCrypto: атрибуты round-trip (кириллица сохраняется)', () async {
    const name = 'Облачное видео.mp4';
    final at = await MegaCrypto.encryptAttributes(
      key: _keyBytes,
      iv: _keyBytes,
      json: '{"n": "$name"}',
    );
    final decoded = await MegaCrypto.decryptAttributes(
      key: _keyBytes,
      iv: _keyBytes,
      atBase64: at,
    );
    expect(decoded, name);
    // Чужой ключ — расшифровка не даёт корректного JSON.
    final otherKey = Uint8List.fromList(List.generate(16, (i) => 200 - i));
    final wrong = MegaCrypto.decryptAttributes(
      key: otherKey,
      iv: otherKey,
      atBase64: at,
    );
    expect(wrong, anyOf(isNull, isNot(name)));
  });

  test('MegaProvider.resolve: расшифрованное имя файла', () async {
    final provider = MegaProvider(api: await _metaApi());
    const guard = UrlGuard();
    final target = guard.detect(_link)!;
    final resolved = await provider.resolve(target);
    expect(resolved.isRootFile, isTrue);
    expect(resolved.displayName, 'Видео с облака.mp4');
    expect(provider.capabilities.resumable, isFalse);
  });

  test('MegaProvider.resolveDownloadUrl: временный URL', () async {
    final provider = MegaProvider(api: await _urlApi());
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_link)!);
    final url = await provider.resolveDownloadUrl(resolved);
    expect(url, 'https://gfs301.storage.mega.nz/file/xyz');
  });

  testWidgets('MegaProvider.transformDownload: расшифровка потока round-trip', (
    tester,
  ) async {
    final provider = MegaProvider(api: await _urlApi());
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_link)!);

    // «Скачивание»: шифруем поток как Mega (CBC без padding, IV = ключ)
    // и подаём в transformDownload — получаем исходные байты.
    final plain = Uint8List.fromList(List.generate(1024, (i) => i % 251));
    final cbc = AesCbc.with128bits(
      macAlgorithm: MacAlgorithm.empty,
      paddingAlgorithm: PaddingAlgorithm.zero,
    );
    final encrypted = cbc.encryptStream(
      Stream.value(plain),
      secretKey: SecretKey(_keyBytes),
      nonce: _keyBytes,
      onMac: (_) {},
    );
    var decrypted = <int>[];
    await tester.runAsync(() async {
      decrypted = await provider
          .transformDownload(resolved, encrypted)
          .fold(<int>[], (acc, chunk) => acc..addAll(chunk));
    });
    expect(decrypted, plain);
  });

  Future<AppError> scenario(int code) async {
    // Реальный command() со stub-транспортом: API возвращает [код].
    final api = MegaApi(client: AppHttpClient(client: _StubClient('[$code]')));
    try {
      await api.command({
        'a': 'g',
        'p': {'handle': _handle},
      });
    } on AppError catch (e) {
      return e;
    }
    return const NetworkError('no-error');
  }

  test('MegaApi.command: коды ошибок маппятся в типизированные', () async {
    expect(await scenario(-9), isA<NotFoundError>());
    expect(await scenario(-2), isA<NotFoundError>());
    expect(await scenario(-4), isA<RateLimitedError>());
    expect(await scenario(-777), isA<ProviderChangedError>());
  });

  test('listFolder: безопасный пустой контракт (корневой файл)', () async {
    final provider = MegaProvider(api: await _metaApi());
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_link)!);
    final page = await provider.listFolder(
      resolved,
      cancelToken: CancellationToken(),
    );
    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('ссылка Mega добавляется в библиотеку с провайдером mega', () {
    const guard = UrlGuard();
    final target = guard.detect(_link)!;
    final source = LinkSource(
      id: 'mega1',
      provider: target.provider,
      url: _link,
      publicId: target.publicId,
      title: 'Mega файл',
      note: '',
      favorite: false,
      addedAt: DateTime(2026, 12, 10),
      isRootFile: target.kind == LinkKind.file,
    );
    final json = source.toJson();
    // Восстановление: провайдер mega не теряется (v0.1.28).
    expect(json['provider'], 'mega');
    final restored = LinkSource.fromJson(json);
    expect(restored.provider, ProviderId.mega);
  });
}

/// Stub-транспорт: возвращает тело как ответ Mega API (HTTP 200).
class _StubClient extends http.BaseClient {
  _StubClient(this.body);

  final String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      request: request,
    );
  }
}
