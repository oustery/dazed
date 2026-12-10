import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Криптография Mega для публичных файловых ссылок (фидбек 2026-12-10,
/// п.6, v1 — только файлы).
///
/// Схема для стандартных файловых ссылок Mega (AES-128), референс
/// megatools: фрагмент ссылки — 22 символа base64url = 16 байт ключа;
/// IV для атрибутов и содержимого — сам ключ. Атрибуты (`at`) — AES-CBC
/// этим ключом и IV; содержимое — тот же ключ/IV, CBC без padding
/// (размер кратен 16).
///
/// ОГРАНИЧЕНИЯ v1 (честно задокументированы): MAC-верификация содержимого
/// не выполняется — целостность обеспечивается HTTPS-транспортом; ЖИВАЯ
/// проверка на реальной публичной ссылке обязательна до активации
/// функции (NEEDS_DEVICE): схема IV — по megatools, при расхождении
/// правится один метод (parseKey). В CI — round-trip тесты собственной
/// схемы + фейковый API.
class MegaCrypto {
  const MegaCrypto._();

  /// CBC без MAC (Mega-атрибуты не содержат MAC пакета) и с нулевым
  /// padding (данные Mega кратны 16 байтам; собственный padding
  /// атрибутов разбирается в [_unpackAttributes]). Синхронная реализация:
  /// атрибуты расшифровываются одним вызовом, поток — блоками.
  static final AesCbc _cbc = AesCbc.with128bits(
    macAlgorithm: MacAlgorithm.empty,
    paddingAlgorithm: PaddingAlgorithm.zero,
  );

  /// Разобрать фрагмент ссылки в (ключ, iv): 22 символа base64url = 16
  /// байт ключа AES-128; IV — сам ключ (megatools). null — некорректно.
  static ({Uint8List key, Uint8List iv})? parseKey(String fragment) {
    final bytes = _decodeB64Url(fragment);
    if (bytes == null || bytes.length != 16) return null;
    return (key: bytes, iv: bytes);
  }

  /// Расшифровать атрибуты (`at`, base64): AES-CBC → снять префикс
  /// 'MEGA', нулевой padding и байт длины padding → JSON {n: имя}.
  /// null — не удалось.
  static Future<String?> decryptAttributes({
    required Uint8List key,
    required Uint8List iv,
    required String atBase64,
  }) async {
    final cipher = _decodeB64Url(atBase64);
    if (cipher == null || cipher.isEmpty || cipher.length % 16 != 0) {
      return null;
    }
    final List<int> plain;
    try {
      plain = await _cbc.decrypt(
        SecretBox(cipher, nonce: iv, mac: Mac.empty),
        secretKey: SecretKey(key),
      );
    } catch (_) {
      return null;
    }
    return _unpackAttributes(plain);
  }

  /// Потоковая расшифровка содержимого (CBC, размер кратен 16 —
  /// download-движок подаёт байты файла целиком).
  static Stream<List<int>> decryptStream(
    Stream<List<int>> raw, {
    required Uint8List key,
    required Uint8List iv,
  }) {
    return _cbc.decryptStream(
      raw,
      secretKey: SecretKey(key),
      nonce: iv,
      mac: Mac.empty,
    );
  }

  /// Обратная операция для round-trip тестов: зашифровать атрибуты
  /// в формате Mega ('MEGA' + JSON + нулевой padding + длина padding).
  static Future<String> encryptAttributes({
    required Uint8List key,
    required Uint8List iv,
    required String json,
  }) async {
    final data = [...utf8.encode('MEGA'), ...utf8.encode(json)];
    // Mega-формат: последний байт = длина padding ВКЛЮЧАЯ сам байт
    // (megajs unpackAttributes); перед ним — нули.
    final padLen = 16 - (data.length % 16);
    final padded = [...data, ...List<int>.filled(padLen - 1, 0), padLen];
    final box = await _cbc.encrypt(
      padded,
      secretKey: SecretKey(key),
      nonce: iv,
    );
    return _encodeB64Url(box.cipherText);
  }

  // ── Вспомогательные ──

  /// Формат Mega: 'MEGA' + JSON + нули + байт длины padding.
  static String? _unpackAttributes(List<int> plain) {
    if (plain.length < 4) return null;
    final marker = String.fromCharCodes(plain.sublist(0, 4));
    if (marker != 'MEGA') return null;
    var end = plain.length;
    while (end > 4 && plain[end - 1] == 0) {
      end--;
    }
    if (end > 4) {
      final padLen = plain[end - 1];
      if (padLen >= 1 && padLen <= 16 && end - padLen >= 4) {
        end -= padLen;
      }
    }
    final jsonBytes = plain.sublist(4, end);
    try {
      final attrs = jsonDecode(utf8.decode(jsonBytes)) as Map<String, dynamic>;
      final name = attrs['n'];
      return name is String && name.isNotEmpty ? name : null;
    } on FormatException {
      return null;
    }
  }

  /// base64url без padding (формат ключей/атрибутов Mega).
  static Uint8List? _decodeB64Url(String input) {
    final normalized = input.replaceAll('-', '+').replaceAll('_', '/');
    final padded = normalized.padRight(((normalized.length + 3) ~/ 4) * 4, '=');
    try {
      return Uint8List.fromList(base64.decode(padded));
    } on FormatException {
      return null;
    }
  }

  static String _encodeB64Url(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}
