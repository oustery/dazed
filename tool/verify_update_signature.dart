#!/usr/bin/env dart

// Проверка подписи update manifest тем же кодом, что и в приложении.
// Использование: dart run tool/verify_update_signature.dart <manifest> <sig>
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dazed/features/updates/data/update_keys.dart'
    show kManifestPublicKeyBase64;

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('usage: verify_update_signature.dart <manifest> <sig>');
    exitCode = 2;
    return;
  }
  final manifest = await File(args[0]).readAsBytes();
  final signature = await File(args[1]).readAsBytes();

  final pubBytes = base64Decode(kManifestPublicKeyBase64);
  final rawKey = pubBytes.length == 44 ? pubBytes.sublist(12) : pubBytes;

  final ok = await Ed25519().verify(
    manifest,
    signature: Signature(
      signature,
      publicKey: SimplePublicKey(rawKey, type: KeyPairType.ed25519),
    ),
  );
  stdout.writeln(ok ? 'SIGNATURE OK' : 'SIGNATURE INVALID');
  exitCode = ok ? 0 : 1;
}
