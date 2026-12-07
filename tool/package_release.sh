#!/usr/bin/env bash
# Формирование релизных артефактов: переименование APK, SHA256SUMS,
# release notes, update.json и его подпись Ed25519 (разделы 9-10 плана).
# Порядок важен: notes -> update.json (вбирает notes) -> подпись.
set -euo pipefail
TAG="${1:?usage: package_release.sh vX.Y.Z}"
VERSION="${TAG#v}"

mkdir -p dist
OUT=build/app/outputs/flutter-apk
cp "$OUT/app-arm64-v8a-release.apk" "dist/Dazed-$VERSION-arm64-v8a.apk"
cp "$OUT/app-armeabi-v7a-release.apk" "dist/Dazed-$VERSION-armeabi-v7a.apk"
# R-14: x86_64 в релизе (эмуляторы и Chromebook).
cp "$OUT/app-x86_64-release.apk" "dist/Dazed-$VERSION-x86_64.apk"

( cd dist && sha256sum Dazed-*.apk > SHA256SUMS )

# release notes: первый блок CHANGELOG.md для этой версии, если он есть
python3 - "$TAG" <<'PY'
import sys, pathlib
tag = sys.argv[1]
notes = []
md = pathlib.Path('CHANGELOG.md')
if md.exists():
    grab = False
    for line in md.read_text(encoding='utf-8').splitlines():
        if line.startswith('## '):
            if grab:
                break
            grab = line.startswith('## ' + tag)
            if grab:
                continue
        elif grab:
            notes.append(line)
if not notes:
    notes = [f'Dazed {tag}.', 'Исправления и улучшения — см. репозиторий.']
pathlib.Path('dist/release_notes.md').write_text(
    '\n'.join(notes).strip() + '\n', encoding='utf-8')
PY

# update manifest (вбирает release notes) — по фактическим versionCode APK
python3 tool/build_update_manifest.py "$TAG" > dist/update.json

# подпись манифеста: openssl Ed25519 (raw), проверка — Dart Ed25519 в приложении
openssl pkeyutl -sign -inkey tool/.signing/ed25519_key.pem -rawin \
  -in dist/update.json -out dist/update.json.sig

base64 -w0 < dist/update.json.sig > dist/update.json.sig.b64

ls -la dist
echo "OK: release artifacts packaged"
