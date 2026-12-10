#!/usr/bin/env bash
# Проверка соответствия тега версии в pubspec.yaml (раздел 10 плана) и
# монотонности build number (v0.1.23: см. комментарий в pubspec.yaml —
# «+1» в каждом релизе делал versionCode всех APK одинаковым, и
# in-app-обновление всегда считало себя актуальным).
set -euo pipefail
TAG="${1:?usage: check_tag_version.sh vX.Y.Z}"
if [[ ! "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "FAIL: tag '$TAG' must match vX.Y.Z" >&2
  exit 1
fi
TAG_VERSION="${TAG#v}"
PUBSPEC_VERSION=$(sed -n 's/^version: \([0-9][0-9.]*\)+[0-9][0-9]*/\1/p' pubspec.yaml)
if [ -z "$PUBSPEC_VERSION" ]; then
  echo "FAIL: cannot read version from pubspec.yaml" >&2
  exit 1
fi
if [ "$TAG_VERSION" != "$PUBSPEC_VERSION" ]; then
  echo "FAIL: tag $TAG_VERSION != pubspec version $PUBSPEC_VERSION" >&2
  exit 1
fi
# Схема build number: major*100000+minor*1000+patch (0.1.23 -> 1023).
# Flutter считает versionCode APK как abiIndex*1000 + build — рост build
# между релизами гарантирует рост versionCode и не переполняет
# 2 100 000 000 до мажора 2.0.
MAJOR="${TAG_VERSION%%.*}"
MINOR_PATCH="${TAG_VERSION#*.}"
MINOR="${MINOR_PATCH%%.*}"
PATCH="${TAG_VERSION##*.}"
EXPECTED_BUILD=$(( MAJOR * 100000 + MINOR * 1000 + PATCH ))
ACTUAL_BUILD=$(sed -n 's/^version: [0-9][0-9.]*+\([0-9][0-9]*\)$/\1/p' pubspec.yaml)
if [ -z "$ACTUAL_BUILD" ]; then
  echo "FAIL: cannot read build number from pubspec.yaml" >&2
  exit 1
fi
if [ "$ACTUAL_BUILD" -lt 2 ]; then
  echo "FAIL: build number $ACTUAL_BUILD must exceed 1 (fixed the 'always up-to-date' bug)" >&2
  exit 1
fi
if [ "$ACTUAL_BUILD" -ne "$EXPECTED_BUILD" ]; then
  echo "FAIL: build number $ACTUAL_BUILD != expected $EXPECTED_BUILD (major*100000+minor*1000+patch)" >&2
  exit 1
fi
echo "OK: tag $TAG matches pubspec version $PUBSPEC_VERSION (build $ACTUAL_BUILD)"
