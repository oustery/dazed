#!/usr/bin/env bash
# Проверка подписанных APK: apksigner, package id, versionCode, ABI и lib/.
# Не полагаемся на имя файла — инспектируем содержимое (раздел 10 плана).
set -euo pipefail
TAG="${1:?usage: verify_apks.sh vX.Y.Z}"
VERSION="${TAG#v}"
BT="$ANDROID_HOME/build-tools"
BT_DIR=$(ls -d "$BT"/* 2>/dev/null | sort -V | tail -1)
AAPT2="$BT_DIR/aapt2"
APKSIGNER="$BT_DIR/apksigner"

OUT=build/app/outputs/flutter-apk
ARM64="$OUT/app-arm64-v8a-release.apk"
ARMV7="$OUT/app-armeabi-v7a-release.apk"
X8664="$OUT/app-x86_64-release.apk"

# R-14: x86_64 добавлен в релиз (эмуляторы и Chromebook). Устаревший 32-бит
# x86 не собирается — только x86_64.
for f in "$ARM64" "$ARMV7" "$X8664"; do
  [ -f "$f" ] || { echo "FAIL: missing $f" >&2; exit 1; }
done

expected_abi() {
  case "$1" in
    arm64) echo "arm64-v8a";;
    armv7) echo "armeabi-v7a";;
    x86_64) echo "x86_64";;
  esac
}

check_apk() {
  local apk="$1" kind="$2"
  local abi; abi=$(expected_abi "$kind")

  echo "== $kind ($apk)"
  "$APKSIGNER" verify --print-certs "$apk" | head -3
  # Подпись должна быть-release (не debug)
  if "$APKSIGNER" verify --print-certs "$apk" | grep -qi "DEBUG"; then
    echo "FAIL: debug-signed APK detected: $apk" >&2; exit 1
  fi

  local badging; badging=$("$AAPT2" dump badging "$apk")
  local package_name version_code native_code
  package_name=$(echo "$badging" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
  version_code=$(echo "$badging" | sed -n "s/^package: name='[^']*' versionCode='\([0-9]*\)'.*/\1/p")
  native_code=$(echo "$badging" | sed -n "s/^native-code: //p")

  [ "$package_name" = "io.github.oustery.dazed" ] || { echo "FAIL: package id $package_name" >&2; exit 1; }
  [ -n "$version_code" ] || { echo "FAIL: versionCode missing" >&2; exit 1; }
  echo "$native_code" | grep -q "$abi" || { echo "FAIL: native-code '$native_code' misses $abi" >&2; exit 1; }

  unzip -l "$apk" | grep -q "lib/$abi/libflutter.so" || { echo "FAIL: libflutter.so missing for $abi" >&2; exit 1; }
  # Чужих ABI в сплит-APK быть не должно (R-14: x86_64 — легальный третий).
  if [ "$abi" = "x86_64" ]; then
    if unzip -l "$apk" | grep -qE 'lib/(armeabi-v7a|arm64-v8a)/'; then
      echo "FAIL: arm libs present in x86_64 APK" >&2; exit 1
    fi
  else
    if unzip -l "$apk" | grep -qE 'lib/(x86|x86_64)/'; then
      echo "FAIL: x86 libs present in $abi APK" >&2; exit 1
    fi
  fi
  echo "$version_code" > "tool/.signing/versioncode_${kind//-/_}"
  echo "OK: package=$package_name versionCode=$version_code abi=$abi"
}

check_apk "$ARM64" arm64
check_apk "$ARMV7" armv7
check_apk "$X8664" x86_64

# versionCode фиксируется по факту: Flutter при --split-per-abi добавляет
# ABI-смещение (base*1000+abiCode), у APK разных ABI значения законно
# различаются — манифест хранит их per-ABI.
VC_ARM64=$(cat tool/.signing/versioncode_arm64)
VC_ARMV7=$(cat tool/.signing/versioncode_armv7)
VC_X8664=$(cat tool/.signing/versioncode_x86_64)
if [ "$VC_ARM64" -le "$VC_ARMV7" ]; then
  echo "FAIL: arm64 versionCode ($VC_ARM64) must exceed armv7 ($VC_ARMV7)" >&2
  exit 1
fi
if [ "$VC_X8664" -le 0 ]; then
  echo "FAIL: x86_64 versionCode missing ($VC_X8664)" >&2
  exit 1
fi
echo "OK: versionCode arm64=$VC_ARM64 armv7=$VC_ARMV7 x86_64=$VC_X8664"
