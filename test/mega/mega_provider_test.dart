import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/core/network/app_http.dart';
import 'package:dazed/core/network/cancellation.dart';
import 'package:dazed/core/security/url_guard.dart';
import 'package:dazed/features/library/domain/link_source.dart';
import 'package:dazed/providers/mega/mega_api.dart';
import 'package:dazed/providers/mega/mega_crypto.dart';
import 'package:dazed/providers/mega/mega_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';

/// Mega v2 (v0.1.30): файловые и папочные ссылки. Транспорт — фейковый
/// MegaApi с фикстурой публичной папки; крипто-схемы покрыты
/// официальными векторами в mega_crypto_test.dart. Живая проверка на
/// реальных ссылках выполнена в прототипе 2026-12-11 (см. CHANGELOG).
const _fileHandle = 'AbCd1234';
// _fileRawKey определён ниже (после данных фикстуры): ключ корневого
// файла согласован с файлом 1 (aes/nonce/mac от его содержимого).
final String _fileKeyFragment = MegaCrypto.encodeB64Url(_fileRawKey);
final _fileLink = 'https://mega.nz/file/$_fileHandle#$_fileKeyFragment';

final Uint8List _shareKey = Uint8List.fromList(
  List.generate(16, (i) => i * 11 + 2),
);
const _folderHandle = 'Fldr5678';
final String _shareFragment = MegaCrypto.encodeB64Url(_shareKey);
final _folderLink = 'https://mega.nz/folder/$_folderHandle#$_shareFragment';

// Узлы фикстуры: корневая папка + вложенная + файлы (как в живой папке).
const _rootNode = 'AAaa0011';
const _subNode = 'BBbb0022';
const _fileNode1 = 'CCcc0033';
const _fileNode2 = 'DDdd0044';

Uint8List _ecbEncrypt(Uint8List key, Uint8List data) {
  final aes = AESEngine()..init(true, KeyParameter(key));
  final out = Uint8List(data.length);
  for (var off = 0; off < data.length; off += 16) {
    aes.processBlock(data, off, out, off);
  }
  return out;
}

/// Ключ узла-файла: raw[i] = aes[i] ^ rest[i] (i<4), rest = nonce+mac.
Uint8List _fileNodeKey({
  required Uint8List aes,
  required Uint8List nonce,
  required Uint8List mac,
}) {
  final rest = Uint8List.fromList([...nonce, ...mac]);
  final raw = Uint8List(32);
  for (var i = 0; i < 16; i++) {
    raw[i] = aes[i] ^ rest[i];
  }
  raw.setRange(16, 32, rest);
  return raw;
}

Uint8List _folderNodeKey(Uint8List key16) => Uint8List.fromList(key16);

final Uint8List _file1Aes = Uint8List.fromList(
  List.generate(16, (i) => i + 21),
);
final Uint8List _file2Aes = Uint8List.fromList(
  List.generate(16, (i) => 120 - i),
);
final Uint8List _nonce1 = Uint8List.fromList(List.generate(8, (i) => i + 100));

// Содержимое файлов фикстуры.
final Uint8List _file1Plain = Uint8List.fromList(
  List.generate(300, (i) => i % 256),
);
final Uint8List _file2Plain = Uint8List.fromList(
  List.generate(50, (i) => 255 - i),
);

/// MAC данных фикстуры (та же схема, что у прод-кода: CBC-MAC чанков
/// 128K..1M + condense, XOR-пары слов). Для маленьких файлов — один
/// чанк: CBC-цепочка по 16-байтным блокам (хвост с нулевым паддингом).
Uint8List _macOf(Uint8List plain, Uint8List aesKey, Uint8List nonce) {
  final ecb = AESEngine()..init(true, KeyParameter(aesKey));
  var mac = Uint8List.fromList([...nonce, ...nonce]);
  void chain(Uint8List blk) {
    for (var i = 0; i < 16; i++) {
      mac[i] ^= blk[i];
    }
    final out = Uint8List(16);
    ecb.processBlock(mac, 0, out, 0);
    mac = out;
  }

  final full = (plain.length ~/ 16) * 16;
  for (var off = 0; off < full; off += 16) {
    chain(Uint8List.sublistView(plain, off, off + 16));
  }
  if (plain.length % 16 != 0) {
    final padded = Uint8List(16);
    padded.setRange(0, plain.length - full, Uint8List.sublistView(plain, full));
    chain(padded);
  }
  // condense одного чанка: acc = ECB(acc ^ m) = ECB(m); в ключ кладутся
  // XOR-ПАРЫ слов: [w0^w1, w2^w3] (8 байт) — как в официальном клиенте.
  final out = Uint8List(16);
  ecb.processBlock(mac, 0, out, 0);
  int word(int i) =>
      (out[i] << 24 | out[i + 1] << 16 | out[i + 2] << 8 | out[i + 3]) &
      0xFFFFFFFF;
  final m01 = word(0) ^ word(4);
  final m23 = word(8) ^ word(12);
  final result = Uint8List(8);
  result[0] = (m01 >> 24) & 0xFF;
  result[1] = (m01 >> 16) & 0xFF;
  result[2] = (m01 >> 8) & 0xFF;
  result[3] = m01 & 0xFF;
  result[4] = (m23 >> 24) & 0xFF;
  result[5] = (m23 >> 16) & 0xFF;
  result[6] = (m23 >> 8) & 0xFF;
  result[7] = m23 & 0xFF;
  return result;
}

// Ожидаемые MAC — вычислены от содержимого (ключ узла несёт MAC данных).
final Uint8List _mac1 = _macOf(_file1Plain, _file1Aes, _nonce1);
final Uint8List _mac2 = _macOf(_file2Plain, _file2Aes, _nonce1);

// Ключ корневого файла: тот же файл 1 фикстуры (aes/nonce/mac согласованы).
final Uint8List _fileRawKey = _fileNodeKey(
  aes: _file1Aes,
  nonce: _nonce1,
  mac: _mac1,
);

/// CTR-шифрование содержимого (симметрично расшифровке).
Uint8List _ctrEncrypt(Uint8List plain, Uint8List aesKey, Uint8List nonce) {
  final aes = AESEngine()..init(true, KeyParameter(aesKey));
  final out = Uint8List(plain.length);
  final counter = Uint8List(16);
  counter.setRange(0, 8, nonce);
  final ks = Uint8List(16);
  var block = 0;
  for (var off = 0; off < plain.length; off += 16) {
    for (var i = 0; i < 8; i++) {
      counter[8 + i] = (block >> (56 - 8 * i)) & 0xFF;
    }
    aes.processBlock(counter, 0, ks, 0);
    final take = (off + 16 <= plain.length) ? 16 : plain.length - off;
    for (var j = 0; j < take; j++) {
      out[off + j] = plain[off + j] ^ ks[j];
    }
    block++;
  }
  return out;
}

class _Fixture {
  _Fixture() {
    file1Cipher = _ctrEncrypt(_file1Plain, _file1Aes, _nonce1);
    file2Cipher = _ctrEncrypt(_file2Plain, _file2Aes, _nonce1);
  }

  Uint8List get file1Plain => _file1Plain;
  Uint8List get file2Plain => _file2Plain;
  late final Uint8List file1Cipher;
  late final Uint8List file2Cipher;

  String nodeKeyB64(Uint8List key) =>
      MegaCrypto.encodeB64Url(_ecbEncrypt(_shareKey, key));

  String attrB64(Uint8List aesKey, String name) =>
      MegaCrypto.encryptAttributes(aesKey: aesKey, json: '{"n": "$name"}');

  /// Ответ листинга (a:'f') — узлы в том виде, как их отдаёт API.
  List<Map<String, dynamic>> get listing => [
    {
      'h': _rootNode,
      't': 1,
      'p': 'Outside00',
      'k': 'owner:${nodeKeyB64(_folderNodeKey(_shareKey))}',
      'a': attrB64(_shareKey, 'Тестовая папка'),
      'ts': 1765000000,
    },
    {
      'h': _fileNode1,
      't': 0,
      'p': _rootNode,
      's': file1Plain.length,
      'k':
          'owner:${nodeKeyB64(_fileNodeKey(aes: _file1Aes, nonce: _nonce1, mac: _mac1))}',
      'a': attrB64(_file1Aes, 'файл один.csv'),
      'ts': 1765000100,
    },
    {
      'h': _subNode,
      't': 1,
      'p': _rootNode,
      'k': 'owner:${nodeKeyB64(_folderNodeKey(_file2Aes))}',
      'a': attrB64(_file2Aes, 'Вложенная'),
      'ts': 1765000200,
    },
    {
      'h': _fileNode2,
      't': 0,
      'p': _subNode,
      's': file2Plain.length,
      'k':
          'owner:${nodeKeyB64(_fileNodeKey(aes: _file2Aes, nonce: _nonce1, mac: _mac2))}',
      'a': attrB64(_file2Aes, 'файл два.bin'),
      'ts': 1765000300,
    },
  ];
}

class _FakeMegaApi extends MegaApi {
  _FakeMegaApi(this.fixture, {this.errorCode});

  final _Fixture fixture;
  final int? errorCode;
  final List<Map<String, dynamic>> commands = [];

  @override
  Future<Map<String, dynamic>> command(
    Map<String, dynamic> action, {
    String? queryN,
  }) async {
    commands.add(action);
    if (errorCode != null) {
      throw const NotFoundError('mega-not-found');
    }
    if (action['a'] == 'f') {
      return {'f': fixture.listing};
    }
    if (action['a'] == 'g') {
      if (action['g'] == 1) {
        return {'url': 'https://gfs301.storage.mega.nz/file/xyz'};
      }
      // Метаданные корневого файла: размер файла 1, атрибуты зашифрованы
      // AES-ключом ССЫЛКИ (resolve расшифровывает имя ключом фрагмента).
      final linkAes = MegaCrypto.fileKeyFromRaw(_fileRawKey).aesKey;
      return {
        's': fixture.file1Plain.length,
        'at': fixture.attrB64(linkAes, 'файл один.csv'),
      };
    }
    throw const ProviderChangedError('mega-error');
  }
}

Future<List<int>> _collect(Stream<List<int>> stream) =>
    stream.fold(<int>[], (acc, chunk) => acc..addAll(chunk));

Stream<List<int>> _stream(List<int> bytes, [int chunkSize = 700]) async* {
  for (var i = 0; i < bytes.length; i += chunkSize) {
    yield bytes.sublist(
      i,
      i + chunkSize > bytes.length ? bytes.length : i + chunkSize,
    );
  }
}

void main() {
  test('гвард: файловая ссылка Mega /file/#key43', () {
    const guard = UrlGuard();
    final target = guard.detect(_fileLink);
    expect(target, isNotNull);
    expect(target!.provider, ProviderId.mega);
    expect(target.kind, LinkKind.file);
    expect(target.publicId, '$_fileHandle#$_fileKeyFragment');
  });

  test('гвард: папочная ссылка /folder/#key22 (+ вложенные подпути)', () {
    const guard = UrlGuard();
    final target = guard.detect(_folderLink);
    expect(target!.kind, LinkKind.folder);
    expect(target.publicId, '$_folderHandle#$_shareFragment');
    // Вложенные подпути игнорируются (листинг r:1 вернёт всё дерево).
    final nested = guard.detect('$_folderLink/folder/$_subNode');
    expect(nested!.publicId, target.publicId);
    expect(nested.kind, LinkKind.folder);
  });

  test('гвард: legacy-форматы #! / #F! / #N!', () {
    const guard = UrlGuard();
    final legacyFile = guard.detect(
      'https://mega.nz/#!$_fileHandle!$_fileKeyFragment',
    );
    expect(legacyFile!.kind, LinkKind.file);
    expect(legacyFile.publicId, '$_fileHandle#$_fileKeyFragment');
    final legacyFolder = guard.detect(
      'https://mega.nz/#F!$_folderHandle!$_shareFragment',
    );
    expect(legacyFolder!.kind, LinkKind.folder);
    final legacyN = guard.detect(
      'https://mega.nz/#N!$_folderHandle!$_shareFragment',
    );
    expect(legacyN!.kind, LinkKind.folder);
  });

  test('гвард: некорректные длины ключей отклоняются', () {
    const guard = UrlGuard();
    // 22 символа у файловой ссылки — без nonce/MAC (не годится).
    expect(
      guard.detect('https://mega.nz/file/$_fileHandle#$_shareFragment'),
      isNull,
    );
    expect(guard.detect('https://mega.nz/file/$_fileHandle'), isNull);
    expect(guard.detect('https://mega.nz/folder/$_folderHandle'), isNull);
    expect(
      guard.detect('https://mega.nz/file/$_fileHandle#$_fileKeyFragment/extra'),
      isNull,
    );
  });

  test('MegaProvider.resolve: корневой файл — имя из атрибутов', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_fileLink)!);
    expect(resolved.isRootFile, isTrue);
    expect(resolved.displayName, 'файл один.csv');
    expect(provider.capabilities.resumable, isTrue);
  });

  test('MegaProvider.resolve: папка — имя корневого узла', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_folderLink)!);
    expect(resolved.isRootFile, isFalse);
    expect(resolved.displayName, 'Тестовая папка');
  });

  test('listFolder: корень папки и вложенная папка', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_folderLink)!);
    final root = await provider.listFolder(
      resolved,
      cancelToken: CancellationToken(),
    );
    expect(root.items.map((i) => i.name), ['файл один.csv', 'Вложенная']);
    expect(root.items.map((i) => i.isFolder), [false, true]);
    expect(root.items.map((i) => i.canDownload), [true, false]);
    expect(root.hasMore, isFalse);
    final sub = await provider.listFolder(
      resolved,
      itemIdentity: _subNode,
      cancelToken: CancellationToken(),
    );
    expect(sub.items.map((i) => i.name), ['файл два.bin']);
  });

  test('resolveDownloadUrl: корневой файл и файл из папки', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final fileLink = await provider.resolve(guard.detect(_fileLink)!);
    expect(
      await provider.resolveDownloadUrl(fileLink),
      'https://gfs301.storage.mega.nz/file/xyz',
    );
    final folderLink = await provider.resolve(guard.detect(_folderLink)!);
    expect(
      await provider.resolveDownloadUrl(folderLink, identity: _fileNode1),
      'https://gfs301.storage.mega.nz/file/xyz',
    );
  });

  test('transformDownload: корневой файл, CTR + MAC', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_fileLink)!);
    // Ключ корневого файла — из ссылки; MAC требует size из meta.
    // Шифруем содержимое файла 1 ключом ССЫЛКИ: фейковый meta возвращает
    // размер файла 1, значит ключи ссылки должны совпадать с файлом 1.
    final keys = MegaCrypto.fileKeyFromRaw(_fileRawKey);
    final cipher = _ctrEncrypt(fixture.file1Plain, keys.aesKey, keys.nonce);
    final decrypted = await _collect(
      provider.transformDownload(resolved, _stream(cipher)),
    );
    expect(decrypted, fixture.file1Plain);
  });

  test('transformDownload: файл из папки (identity из листинга)', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_folderLink)!);
    final decrypted = await _collect(
      provider.transformDownload(
        resolved,
        _stream(fixture.file1Cipher),
        identity: _fileNode1,
      ),
    );
    expect(decrypted, fixture.file1Plain);
  });

  test('transformDownload: докачка с offset (CTR-счётчик смещается)', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_folderLink)!);
    final tail = await _collect(
      provider.transformDownload(
        resolved,
        _stream(fixture.file1Cipher.sublist(150)),
        byteOffset: 150,
        identity: _fileNode1,
      ),
    );
    expect(tail, fixture.file1Plain.sublist(150));
  });

  test('transformDownload: MAC-расхождение → IntegrityError', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_folderLink)!);
    final corrupted = Uint8List.fromList(fixture.file1Cipher);
    corrupted[100] ^= 0x01;
    await expectLater(
      _collect(
        provider.transformDownload(
          resolved,
          _stream(corrupted),
          identity: _fileNode1,
        ),
      ),
      throwsA(isA<IntegrityError>()),
    );
  });

  test('папка недоступна (-9) → NotFoundError', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture, errorCode: -9));
    const guard = UrlGuard();
    await expectLater(
      provider.resolve(guard.detect(_folderLink)!),
      throwsA(isA<NotFoundError>()),
    );
  });

  test('listFolder: отменённый токен → CancelledError', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_folderLink)!);
    final token = CancellationToken()..cancel();
    await expectLater(
      provider.listFolder(resolved, cancelToken: token),
      throwsA(isA<CancelledError>()),
    );
  });

  test('MegaApi.command: коды ошибок маппятся в типизированные', () async {
    Future<AppError> scenario(int code) async {
      final api = MegaApi(
        client: AppHttpClient(client: _StubClient('[$code]')),
      );
      try {
        await api.command({'a': 'g', 'p': _fileHandle});
      } on AppError catch (e) {
        return e;
      }
      return const NetworkError('no-error');
    }

    expect(await scenario(-9), isA<NotFoundError>());
    expect(await scenario(-2), isA<NotFoundError>());
    expect(await scenario(-4), isA<RateLimitedError>());
    expect(await scenario(-777), isA<ProviderChangedError>());
  });

  test('listFolder: корневой файл — безопасный пустой контракт', () async {
    final fixture = _Fixture();
    final provider = MegaProvider(api: _FakeMegaApi(fixture));
    const guard = UrlGuard();
    final resolved = await provider.resolve(guard.detect(_fileLink)!);
    final page = await provider.listFolder(
      resolved,
      cancelToken: CancellationToken(),
    );
    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('ссылка Mega добавляется в библиотеку с провайдером mega', () {
    const guard = UrlGuard();
    final target = guard.detect(_folderLink)!;
    final source = LinkSource(
      id: 'mega1',
      provider: target.provider,
      url: _folderLink,
      publicId: target.publicId,
      title: 'Mega папка',
      note: '',
      favorite: false,
      addedAt: DateTime(2026, 12, 11),
      isRootFile: target.kind == LinkKind.file,
    );
    final restored = LinkSource.fromJson(source.toJson());
    expect(restored.provider, ProviderId.mega);
    expect(restored.isRootFile, isFalse);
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
