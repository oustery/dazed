#!/usr/bin/env bash
# Проверка соответствия тега версии в pubspec.yaml (раздел 10 плана).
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
echo "OK: tag $TAG matches pubspec version $PUBSPEC_VERSION"
