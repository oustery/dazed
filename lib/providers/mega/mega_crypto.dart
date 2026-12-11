import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../../../core/errors/app_error.dart';

/// Криптография Mega.nz v2 (v0.1.30): файловые и папочные публичные ссылки.
///
/// Схема сверена с официальным клиентом (meganz/webclient: fileTextEditor
/// verify, transfers/utils condenseMacs, fm/fileTextEditor) и проверена
/// на реальных публичных ссылках + официальных тест-векторах MAC:
///
/// - Файловая ссылка `/file/<h>#<key>`: key = 32 байта (43 симв.
///   base64url) = 8 слов: [0..3] AES-128-ключ XOR-нутый со словами
///   [4..7]; слова [4..5] = CTR-nonce; слова [6..7] = ожидаемый MAC
///   (пары слов condensed MAC).
/// - Папочная ссылка `/folder/<h>#<key>`: key = 16 байт (22 симв.) —
///   share-ключ; ключи узлов расшифровываются AES-ECB этим ключом
///   (файлы — 8 слов, папки — 4 слова).
/// - Атрибуты (`at`): AES-CBC, IV = 0, ключ = XOR-половины; внутри
///   'MEGA' + JSON {n: имя} + нулевой паддинг (последний байт — длина
///   паддинга).
/// - Содержимое: AES-128-CTR, счётчик 128-бит = nonce(8 байт) ||
///   номер 16-байтного блока (big-endian, 64 бита). Потоковое,
///   возобновляемое через Range + смещение счётчика.
/// - Целостность: CBC-MAC по чанкам (128K, 256K, … до 1M, далее по 1M);
///   чанк добивается нулями до кратности 16, CBC-цепочка с IV =
///   nonce||nonce, MAC чанка = последний блок; condensed MAC =
///   AES-ECB-цепочка XOR-аккумуляции чанковых MAC; сверяется со
///   словами [6..7] ключа. MAC считается только при полной загрузке
///   с нуля (при докачке цепочка от начала недоступна).
class MegaCrypto {
  const MegaCrypto._();

  /// AES-ECB на одном 16-байтном блоке (шифрование).
  static Uint8List aesEncryptBlock(Uint8List key, Uint8List block) {
    final aes = AESEngine()..init(true, KeyParameter(key));
    final out = Uint8List(16);
    aes.processBlock(block, 0, out, 0);
    return out;
  }

  /// AES-ECB расшифровка данных, кратных 16 (ключи узлов Mega).
  static Uint8List _aesEcbDecrypt(Uint8List key, Uint8List data) {
    final aes = AESEngine()..init(false, KeyParameter(key));
    final out = Uint8List(data.length);
    for (var off = 0; off < data.length; off += 16) {
      aes.processBlock(data, off, out, off);
    }
    return out;
  }

  /// AES-CBC расшифровка данных, кратных 16, с нулевым IV (атрибуты).
  static Uint8List _aesCbcZeroIvDecrypt(Uint8List key, Uint8List data) {
    final cbc = CBCBlockCipher(AESEngine())
      ..init(
        false,
        ParametersWithIV<KeyParameter>(KeyParameter(key), Uint8List(16)),
      );
    final out = Uint8List(data.length);
    for (var off = 0; off < data.length; off += 16) {
      cbc.processBlock(data, off, out, off);
    }
    return out;
  }

  /// AES-CBC шифрование данных, кратных 16, с нулевым IV (для тестов).
  static Uint8List encryptAttributesRaw(Uint8List key, Uint8List plain) {
    final cbc = CBCBlockCipher(AESEngine())
      ..init(
        true,
        ParametersWithIV<KeyParameter>(KeyParameter(key), Uint8List(16)),
      );
    final out = Uint8List(plain.length);
    for (var off = 0; off < plain.length; off += 16) {
      cbc.processBlock(plain, off, out, off);
    }
    return out;
  }

  // ── Разбор ключей ──

  /// Фрагмент файловой ссылки (43 симв. base64url = 32 байта).
  /// Возвращает (aesKey16, nonce8, expectedMac8) или null.
  static ({Uint8List aesKey, Uint8List nonce, Uint8List expectedMac})?
  parseFileKeyFragment(String fragment) {
    final bytes = decodeB64Url(fragment);
    if (bytes == null || bytes.length != 32) return null;
    return fileKeyFromRaw(bytes);
  }

  /// Распаковка 32-байтного ключа файла (ссылка или узел папки):
  /// AES-ключ = XOR половин, nonce = байты [16..24], ожидаемый MAC
  /// = байты [24..32].
  static ({Uint8List aesKey, Uint8List nonce, Uint8List expectedMac})
  fileKeyFromRaw(Uint8List raw) {
    final aes = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      aes[i] = raw[i] ^ raw[i + 16];
    }
    return (
      aesKey: aes,
      nonce: Uint8List.sublistView(raw, 16, 24),
      expectedMac: Uint8List.sublistView(raw, 24, 32),
    );
  }

  /// Расшифровка ключа узла папки share-ключом (AES-ECB). Файлы —
  /// 32 байта (передать в [fileKeyFromRaw]), папки — 16 байт.
  static Uint8List decryptNodeKey(Uint8List shareKey, Uint8List encryptedKey) {
    if (encryptedKey.isEmpty || encryptedKey.length % 16 != 0) {
      throw const InvalidLinkError('mega-node-key');
    }
    return _aesEcbDecrypt(shareKey, encryptedKey);
  }

  /// Фрагмент папочной ссылки (22 симв. base64url = 16 байт share-ключ).
  static Uint8List? parseShareKeyFragment(String fragment) {
    final bytes = decodeB64Url(fragment);
    if (bytes == null || bytes.length != 16) return null;
    return bytes;
  }

  /// base64url без padding (формат ключей/атрибутов Mega). null —
  /// некорректная строка.
  static Uint8List? decodeB64Url(String input) {
    final normalized = input.replaceAll('-', '+').replaceAll('_', '/');
    final padded = normalized.padRight(((normalized.length + 3) ~/ 4) * 4, '=');
    try {
      return Uint8List.fromList(base64.decode(padded));
    } on FormatException {
      return null;
    }
  }

  /// Обратное [decodeB64Url]: байты → base64url без padding.
  static String encodeB64Url(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  // ── Атрибуты ──

  /// Расшифровать атрибуты узла (`at`, base64): AES-CBC, IV = 0 →
  /// 'MEGA' + JSON {n: имя} + нулевой паддинг. Возвращает имя или null.
  static String? decryptAttributes({
    required Uint8List aesKey,
    required String atBase64,
  }) {
    final cipher = decodeB64Url(atBase64);
    if (cipher == null || cipher.isEmpty || cipher.length % 16 != 0) {
      return null;
    }
    final plain = _aesCbcZeroIvDecrypt(aesKey, cipher);
    var end = plain.length;
    while (end > 4 && plain[end - 1] == 0) {
      end--;
    }
    if (end <= 4) return null;
    final jsonBytes = plain.sublist(4, end);
    try {
      final text = utf8.decode(jsonBytes);
      final attrs = jsonDecode(text) as Map<String, dynamic>;
      final name = attrs['n'];
      return name is String && name.isNotEmpty ? name : null;
    } on FormatException {
      return null;
    }
  }

  /// Обратная операция для round-trip тестов: 'MEGA' + JSON + нулевой
  /// паддинг (формат реального Mega: без байта длины паддинга — сверено
  /// с megajs packAttributes и mega.py; расшифровка обрезает нули).
  static String encryptAttributes({
    required Uint8List aesKey,
    required String json,
  }) {
    final data = [...utf8.encode('MEGA'), ...utf8.encode(json)];
    final pad = (16 - data.length % 16) % 16;
    final padded = [...data, ...List<int>.filled(pad, 0)];
    return encodeB64Url(
      encryptAttributesRaw(aesKey, Uint8List.fromList(padded)),
    );
  }

  // ── Поток содержимого (CTR + MAC) ──

  /// Расшифровка потока содержимого (CTR) с MAC-верификацией.
  ///
  /// [byteOffset] — позиция в файле, с которой продолжается поток
  /// (докачка Range): счётчик CTR смещается соответственно. MAC
  /// считается только при [byteOffset] == 0 и известных [sizeBytes] и
  /// [expectedMac] — при докачке цепочка от начала файла недоступна.
  static Stream<List<int>> decryptStream(
    Stream<List<int>> raw, {
    required Uint8List aesKey,
    required Uint8List nonce,
    int byteOffset = 0,
    int? sizeBytes,
    Uint8List? expectedMac,
  }) {
    final engine = _StreamDecryptor(
      aesKey: aesKey,
      nonce: nonce,
      byteOffset: byteOffset,
      expectedMac: expectedMac,
    );
    return engine.run(raw);
  }
}

/// Состояние потоковой расшифровки (CTR + чанковый MAC).
class _StreamDecryptor {
  _StreamDecryptor({
    required this.aesKey,
    required this.nonce,
    required this.byteOffset,
    required this.expectedMac,
  });

  final Uint8List aesKey;
  final Uint8List nonce;
  final int byteOffset;
  final Uint8List? expectedMac;

  final AESEngine _aes = AESEngine();
  AESEngine? _macAes; // отдельный ECB-движок для MAC-цепочки
  final Uint8List _counterBlock = Uint8List(16);
  final Uint8List _keystream = Uint8List(16);
  final List<int> _buffer = [];

  /// Курсор потреблённого префикса буфера (вместо removeRange — O(n)).
  int _bufStart = 0;
  final List<Uint8List> _chunkMacs = [];

  /// Сколько байт keystream текущего блока уже потреблено (для докачки
  /// с позиции, не кратной 16: первый блок начинается внутри блока).
  int _ksOffset = 0;

  late final bool _macActive;
  late int _pos; // позиция от начала файла (обработанных байт)
  late int _nextBoundary;
  int _chunkIndex = 0; // номер следующего чанка (размер = (i+1)*128K, cap 1M)
  late Uint8List _macState; // 16 байт
  int _blockIndex = 0;

  /// Размер чанка по индексу: 128K, 256K, 384K, … cap 1M
  /// (официальный клиент: `pos += min(i++, 8) << 17`).
  static int _chunkSize(int index) {
    final i = index + 1;
    return (i > 8 ? 8 : i) * 131072;
  }

  void _initMac() {
    _macState = Uint8List.fromList([...nonce, ...nonce]);
    _chunkMacs.clear();
    _pos = 0;
    _chunkIndex = 0;
    _nextBoundary = _chunkSize(0);
    _macActive = true;
  }

  Stream<List<int>> run(Stream<List<int>> raw) {
    _aes.init(true, KeyParameter(aesKey));
    // Начальный счётчик: nonce(8) || блок(8, BE).
    _counterBlock.setRange(0, 8, nonce);
    final offsetBlocks = byteOffset ~/ 16;
    for (var i = 0; i < 8; i++) {
      _counterBlock[8 + i] = (offsetBlocks >> (56 - 8 * i)) & 0xFF;
    }
    _blockIndex = offsetBlocks;
    _ksOffset = byteOffset % 16;
    if (byteOffset == 0 && expectedMac != null) {
      _macAes = AESEngine()..init(true, KeyParameter(aesKey));
      _initMac();
    } else {
      _macActive = false;
      _macState = Uint8List(16);
    }

    late StreamController<List<int>> controller;
    Future<void> drain() async {
      while (true) {
        // Первый блок докачки: потребляем только хвост keystream-блока.
        final need = 16 - _ksOffset;
        if (_buffer.length - _bufStart < need) break;
        final block = Uint8List.fromList(
          _buffer.sublist(_bufStart, _bufStart + need),
        );
        _bufStart += need;
        final plain = _decryptBlock(block, need);
        controller.add(plain);
        if (_macActive) {
          _updateMac(plain);
          _pos += need;
          if (_pos >= _nextBoundary) {
            _pushChunkMac();
          }
        }
      }
      if (_bufStart == _buffer.length && _bufStart > 0) {
        // Компактация: потреблённый префикс больше не нужен
        // (курсор вместо removeRange — O(n) на весь поток).
        _buffer.clear();
        _bufStart = 0;
      }
    }

    controller = StreamController<List<int>>(
      onListen: () async {
        try {
          await for (final chunk in raw) {
            _buffer.addAll(chunk);
            await drain();
          }
          await _finish(controller);
        } catch (e, st) {
          controller.addError(e, st);
        } finally {
          await controller.close();
        }
      },
    );
    return controller.stream;
  }

  Uint8List _decryptBlock(Uint8List block, int length) {
    _aes.processBlock(_counterBlock, 0, _keystream, 0);
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = block[i] ^ _keystream[_ksOffset + i];
    }
    _ksOffset = 0;
    _advanceCounter();
    return out;
  }

  void _advanceCounter() {
    _blockIndex++;
    final v = _blockIndex;
    for (var i = 0; i < 8; i++) {
      _counterBlock[8 + i] = (v >> (56 - 8 * i)) & 0xFF;
    }
  }

  void _updateMac(Uint8List plain) {
    for (var i = 0; i < 16; i++) {
      _macState[i] ^= plain[i];
    }
    // Отдельный выходной буфер: pointycastle не гарантирует поведение
    // при совпадении входного и выходного блоков.
    final out = Uint8List(16);
    _macAes!.processBlock(_macState, 0, out, 0);
    _macState = out;
  }

  void _pushChunkMac() {
    _chunkMacs.add(Uint8List.fromList(_macState));
    _macState = Uint8List.fromList([...nonce, ...nonce]);
    _chunkIndex++;
    _nextBoundary += _chunkSize(_chunkIndex);
  }

  Future<void> _finish(StreamController<List<int>> controller) async {
    if (_buffer.length > _bufStart) {
      final tail = Uint8List.fromList(_buffer.sublist(_bufStart));
      _buffer.clear();
      _bufStart = 0;
      final plain = Uint8List(tail.length);
      _aes.processBlock(_counterBlock, 0, _keystream, 0);
      for (var i = 0; i < tail.length; i++) {
        plain[i] = tail[i] ^ _keystream[_ksOffset + i];
      }
      _ksOffset = 0;
      controller.add(plain);
      if (_macActive) {
        // Хвост чанка входит в MAC в РАСШИФРОВАННОМ виде (как полные
        // блоки выше — _updateMac получает plaintext) с нулевым
        // паддингом до 16.
        final padded = Uint8List(16);
        padded.setAll(0, plain);
        for (var i = 0; i < 16; i++) {
          _macState[i] ^= padded[i];
        }
        final out = Uint8List(16);
        _macAes!.processBlock(_macState, 0, out, 0);
        _macState = out;
        _pos += tail.length;
        _chunkMacs.add(Uint8List.fromList(_macState));
      }
    } else if (_macActive && _pos > 0 && _pos < _nextBoundary) {
      // Хвостовый неполный чанк (файл кратен 16, но границу не достиг):
      // текущее состояние — MAC последнего чанка.
      _chunkMacs.add(Uint8List.fromList(_macState));
    }
    if (_macActive && expectedMac != null) {
      final condensed = _condenseMacs();
      // Официальный клиент (verifyIntegrity): key[6] == mac[0]^mac[1],
      // key[7] == mac[2]^mac[3] — слова condensed MAC сравниваются
      // попарно XOR-ом.
      int word(int i) =>
          (condensed[i] << 24 |
              condensed[i + 1] << 16 |
              condensed[i + 2] << 8 |
              condensed[i + 3]) &
          0xFFFFFFFF;
      final m01 = word(0) ^ word(4);
      final m23 = word(8) ^ word(12);
      final expected = _expectedWords();
      if (m01 != expected[0] || m23 != expected[1]) {
        throw const IntegrityError('mega-mac-mismatch');
      }
    }
  }

  Uint8List _condenseMacs() {
    var acc = Uint8List(16);
    for (final m in _chunkMacs) {
      for (var i = 0; i < 16; i++) {
        acc[i] ^= m[i];
      }
      final out = Uint8List(16);
      _macAes!.processBlock(acc, 0, out, 0);
      acc = out;
    }
    return acc;
  }

  List<int> _expectedWords() {
    final mac = expectedMac!;
    return [
      ((mac[0] << 24 | mac[1] << 16 | mac[2] << 8 | mac[3]) & 0xFFFFFFFF),
      ((mac[4] << 24 | mac[5] << 16 | mac[6] << 8 | mac[7]) & 0xFFFFFFFF),
    ];
  }
}

// ── Вспомогательные ──

// (вспомогательные функции base64url вынесены в MegaCrypto.decodeB64Url
// и MegaCrypto.encodeB64Url)
