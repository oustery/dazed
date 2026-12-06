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

for f in "$ARM64" "$ARMV7"; do
  [ -f "$f" ] || { echo "FAIL: missing $f" >&2; exit 1; }
done

expected_abi() {
  case "$1" in
    arm64) echo "arm64-v8a";;
    armv7) echo "armeabi-v7a";;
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
  if unzip -l "$apk" | grep -qE 'lib/(x86|x86_64)/'; then
    echo "FAIL: x86 libs present, must be arm-only" >&2; exit 1
  fi
  echo "$version_code" > "tool/.signing/versioncode_${kind//-/_}"
  echo "OK: package=$package_name versionCode=$version_code abi=$abi"
}

check_apk "$ARM64" arm64
check_apk "$ARMV7" armv7

# versionCode должен совпадать у обоих APK (стратегия: одинаковый base versionCode,
# ABI различается только нативной lib/ — фиксируем фактические значения в manifest).
# Flutter при --split-per-abi добавляет ABI-смещение (base*1000+abiCode):
# versionCode у APK разных ABI законно различаются, фиксируем фактические
# значения в манифесте per-ABI.
VC_ARM64=$(cat tool/.signing/versioncode_arm64)
VC_ARMV7=$(cat tool/.signing/versioncode_armv7)
if [ "$VC_ARM64" -le "$VC_ARMV7" ]; then
  echo "FAIL: arm64 versionCode ($VC_ARM64) must exceed armv7 ($VC_ARMV7)" >&2
  exit 1
fi
echo "OK: versionCode arm64=$VC_ARM64 armv7=$VC_ARMV7"
