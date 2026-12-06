#!/usr/bin/env bash
# Восстановление материала подписи из GitHub secrets (environment: release).
# Файлы создаются временно и не коммитятся (.gitignore).
set -euo pipefail

fail() { echo "FAIL: $*" >&2; exit 1; }

: "${KEYSTORE_BASE64:?missing KEYSTORE_BASE64}"
: "${KEYSTORE_PASSWORD:?missing KEYSTORE_PASSWORD}"
: "${KEY_ALIAS:?missing KEY_ALIAS}"
: "${KEY_PASSWORD:?missing KEY_PASSWORD}"
: "${ED25519_PRIVATE_KEY:?missing ED25519_PRIVATE_KEY}"

mkdir -p android/app tool/.signing

echo "$KEYSTORE_BASE64" | base64 -d > android/app/dazed-release.jks
echo "$ED25519_PRIVATE_KEY" > tool/.signing/ed25519_key.pem
chmod 600 android/app/dazed-release.jks tool/.signing/ed25519_key.pem

# key.properties читается android/app/build.gradle.kts
cat > android/key.properties <<EOF
storeFile=../app/dazed-release.jks
storePassword=${KEYSTORE_PASSWORD}
keyAlias=${KEY_ALIAS}
keyPassword=${KEY_PASSWORD}
EOF

echo "OK: keystore and manifest key restored"
