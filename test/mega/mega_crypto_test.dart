import 'dart:async';
import 'dart:typed_data';

import 'package:dazed/core/errors/app_error.dart';
import 'package:dazed/providers/mega/mega_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';

/// Крипто-схема Mega v2 (v0.1.30): сверена с официальным клиентом
/// (meganz/webclient fileTextEditor.verify + transfers/utils
/// condenseMacs) и проверена на официальных тест-векторах MAC из
/// test/transfers_test.js, а также на живых публичных ссылках
/// (прототип 2026-12-11: файл tMsDRDjQ#, папка LtVDiCyQ#).
const _officialAesWords = [0x01234567, 0x89ABCDEF, 0x02468ACE, 0x13579BDF];
const _officialNonceWords = [0x0BADF00D, 0x00DDBA11];
// filekey из transfers_test.js (слова 6..7 = ожидаемый MAC).
const _vector77MacWords = [0x9B9509CE, 0x57D70007];
const _vectorBigMacWords = [0x7E8B5A04, 0x9573DE29];

Uint8List _wordsToBytes(List<int> words) {
  final out = Uint8List(words.length * 4);
  for (var i = 0; i < words.length; i++) {
    final w = words[i] & 0xFFFFFFFF;
    out[i * 4] = (w >> 24) & 0xFF;
    out[i * 4 + 1] = (w >> 16) & 0xFF;
    out[i * 4 + 2] = (w >> 8) & 0xFF;
    out[i * 4 + 3] = w & 0xFF;
  }
  return out;
}

/// Данные официального вектора: data[i] = (i*7 + (i>>9)) & 0xFF.
Uint8List _officialData(int size) {
  final data = Uint8List(size);
  for (var i = 0; i < size; i++) {
    data[i] = (i * 7 + (i >> 9)) & 0xFF;
  }
  return data;
}

/// 32-байтный ключ файла из официальных слов:
/// raw[i] = aes[i] ^ rest[i] (i<4); rest = [nonce0, nonce1, mac01, mac23].
Uint8List _officialRawKey(List<int> macWords) {
  final rest = [..._officialNonceWords, ...macWords];
  return _wordsToBytes([
    for (var i = 0; i < 4; i++) _officialAesWords[i] ^ rest[i],
    ...rest,
  ]);
}

/// CTR-шифрование (симметрично расшифровке): keystream XOR.
Uint8List _ctrEncrypt(
  Uint8List plain,
  Uint8List aesKey,
  Uint8List nonce,
  int startBlock,
) {
  final aes = AESEngine()..init(true, KeyParameter(aesKey));
  final out = Uint8List(plain.length);
  final counter = Uint8List(16);
  counter.setRange(0, 8, nonce);
  final ks = Uint8List(16);
  var block = startBlock;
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

Stream<List<int>> _bytesStream(List<int> bytes, [int chunkSize = 1500]) async* {
  for (var i = 0; i < bytes.length; i += chunkSize) {
    yield bytes.sublist(
      i,
      i + chunkSize > bytes.length ? bytes.length : i + chunkSize,
    );
  }
}

Future<List<int>> _collect(Stream<List<int>> stream) =>
    stream.fold(<int>[], (acc, chunk) => acc..addAll(chunk));

void main() {
  group('MegaCrypto: разбор ключей', () {
    test('файловый ключ: 43 символа → AES/nonce/MAC (32 байта)', () {
      final raw = _officialRawKey(_vector77MacWords);
      final fragment = MegaCrypto.encodeB64Url(raw);
      expect(fragment.length, 43);
      final keys = MegaCrypto.parseFileKeyFragment(fragment);
      expect(keys, isNotNull);
      // AES-ключ = XOR половин = официальные слова 0..3.
      expect(keys!.aesKey, _wordsToBytes(_officialAesWords));
      expect(keys.nonce, _wordsToBytes(_officialNonceWords));
      expect(keys.expectedMac, _wordsToBytes(_vector77MacWords));
      // 44 символа (33 байта) — некорректно.
      expect(MegaCrypto.parseFileKeyFragment('${fragment}A'), isNull);
    });

    test('share-ключ папки: 22 символа → 16 байт', () {
      final share = Uint8List.fromList(List.generate(16, (i) => i * 17 + 3));
      final fragment = MegaCrypto.encodeB64Url(share);
      expect(fragment.length, 22);
      expect(MegaCrypto.parseShareKeyFragment(fragment), share);
      expect(
        MegaCrypto.parseShareKeyFragment(fragment.substring(0, 21)),
        isNull,
      );
    });
  });

  group('MegaCrypto: атрибуты', () {
    test('round-trip с кириллицей (CBC, IV=0, MEGA+JSON)', () {
      const name = 'Видео с облака.mp4';
      final aes = Uint8List.fromList(List.generate(16, (i) => i + 7));
      final at = MegaCrypto.encryptAttributes(
        aesKey: aes,
        json: '{"n": "$name"}',
      );
      final decoded = MegaCrypto.decryptAttributes(aesKey: aes, atBase64: at);
      expect(decoded, name);
      // Чужой ключ — мусор или null, но не имя.
      final wrong = MegaCrypto.decryptAttributes(
        aesKey: Uint8List.fromList(List.generate(16, (i) => 255 - i)),
        atBase64: at,
      );
      expect(wrong, anyOf(isNull, isNot(name)));
    });
  });

  group('MegaCrypto: узлы папки', () {
    test('ключ узла расшифровывается share-ключом (ECB)', () {
      final share = Uint8List.fromList(List.generate(16, (i) => i * 3 + 1));
      // 32-байтный ключ узла: AES-ключ = XOR половин — строим так,
      // чтобы XOR половин давал официальные слова AES-ключа.
      const secondHalfWords = [
        0x01020304,
        0x05060708,
        0x090A0B0C,
        0x0D0E0F10,
        0x11223344,
        0x55667788,
        0x99AABBCC,
        0xDDEEFF00,
      ];
      final firstHalfWords = [
        for (var i = 0; i < 4; i++) _officialAesWords[i] ^ secondHalfWords[i],
      ];
      final nodeKey = _wordsToBytes([...firstHalfWords, ...secondHalfWords]);
      // Mega шифрует ключи узлов ECB share-ключом: обратная операция —
      // ECB-дешифровка; проверяем на симметрии ECB-шифрованием.
      final enc = <int>[];
      for (var i = 0; i < nodeKey.length; i += 16) {
        enc.addAll(
          MegaCrypto.aesEncryptBlock(
            share,
            Uint8List.sublistView(nodeKey, i, i + 16),
          ),
        );
      }
      final dec = MegaCrypto.decryptNodeKey(share, Uint8List.fromList(enc));
      expect(dec, nodeKey);
      expect(
        MegaCrypto.fileKeyFromRaw(dec).aesKey,
        _wordsToBytes(_officialAesWords),
      );
    });
  });

  group('MegaCrypto: CTR + MAC (официальные векторы)', () {
    Future<void> verifySize(int size, List<int> macWords) async {
      final raw = _officialRawKey(macWords);
      final keys = MegaCrypto.fileKeyFromRaw(raw);
      final plain = _officialData(size);
      final cipher = _ctrEncrypt(plain, keys.aesKey, keys.nonce, 0);
      final decrypted = await _collect(
        MegaCrypto.decryptStream(
          _bytesStream(cipher),
          aesKey: keys.aesKey,
          nonce: keys.nonce,
          sizeBytes: size,
          expectedMac: keys.expectedMac,
        ),
      );
      expect(decrypted, plain);
    }

    test('вектор 77 байт (хвост 13 байт в MAC, паддинг нулями)', () async {
      await verifySize(77, _vector77MacWords);
    });

    test('вектор 5768409 байт (9 чанков, границы 128K…1M)', () async {
      await verifySize(5768409, _vectorBigMacWords);
    });

    test('повреждённый байт → IntegrityError', () async {
      final raw = _officialRawKey(_vector77MacWords);
      final keys = MegaCrypto.fileKeyFromRaw(raw);
      final plain = _officialData(77);
      final cipher = _ctrEncrypt(plain, keys.aesKey, keys.nonce, 0);
      cipher[70] ^= 0x01;
      await expectLater(
        _collect(
          MegaCrypto.decryptStream(
            _bytesStream(cipher),
            aesKey: keys.aesKey,
            nonce: keys.nonce,
            sizeBytes: 77,
            expectedMac: keys.expectedMac,
          ),
        ),
        throwsA(isA<IntegrityError>()),
      );
    });

    test('частичный поток без size — MAC выключен, байты совпадают', () async {
      final raw = _officialRawKey(_vector77MacWords);
      final keys = MegaCrypto.fileKeyFromRaw(raw);
      final plain = _officialData(77);
      final cipher = _ctrEncrypt(plain, keys.aesKey, keys.nonce, 0);
      final part = await _collect(
        MegaCrypto.decryptStream(
          _bytesStream(cipher.sublist(0, 40)),
          aesKey: keys.aesKey,
          nonce: keys.nonce,
        ),
      );
      expect(part, plain.sublist(0, 40));
    });
  });

  group('MegaCrypto: докачка (CTR от смещения)', () {
    test('byteOffset продолжает поток побайтно', () async {
      final raw = _officialRawKey(_vector77MacWords);
      final keys = MegaCrypto.fileKeyFromRaw(raw);
      final plain = _officialData(300);
      final cipher = _ctrEncrypt(plain, keys.aesKey, keys.nonce, 0);
      for (final offset in [1, 15, 16, 31, 150]) {
        final tail = await _collect(
          MegaCrypto.decryptStream(
            _bytesStream(cipher.sublist(offset)),
            aesKey: keys.aesKey,
            nonce: keys.nonce,
            byteOffset: offset,
          ),
        );
        expect(tail, plain.sublist(offset), reason: 'offset=$offset');
      }
    });

    test('докачка частями (движок склеивает Range-порции)', () async {
      final raw = _officialRawKey(_vector77MacWords);
      final keys = MegaCrypto.fileKeyFromRaw(raw);
      final plain = _officialData(300);
      final cipher = _ctrEncrypt(plain, keys.aesKey, keys.nonce, 0);
      final first = await _collect(
        MegaCrypto.decryptStream(
          _bytesStream(cipher.sublist(0, 128)),
          aesKey: keys.aesKey,
          nonce: keys.nonce,
          byteOffset: 0,
        ),
      );
      final second = await _collect(
        MegaCrypto.decryptStream(
          _bytesStream(cipher.sublist(128)),
          aesKey: keys.aesKey,
          nonce: keys.nonce,
          byteOffset: 128,
        ),
      );
      expect([...first, ...second], plain);
    });
  });
}
