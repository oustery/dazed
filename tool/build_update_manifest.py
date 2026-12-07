#!/usr/bin/env python3
"""Сборка update.json (update manifest) для in-app обновлений Dazed.

Читает фактический versionCode/packageId из проверенных APK (записаны
verify_apks.sh) и создаёт манифест по схеме раздела 9 плана.
"""
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

SCHEMA = {
    "manifestVersion": 1,
}


def sha256_of(path: Path) -> str:
    import hashlib
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    tag = sys.argv[1]
    version = tag[1:]
    # Базовый versionCode — build number из pubspec.yaml
    pubspec = Path("pubspec.yaml").read_text(encoding="utf-8")
    m = re.search(r"^version:\s*([0-9.]+)\+([0-9]+)\s*$", pubspec, re.M)
    if not m:
        print("FAIL: cannot parse pubspec version", file=sys.stderr)
        return 1
    base_version_code = int(m.group(2))

    def recorded(kind: str) -> int:
        f = Path(f"tool/.signing/versioncode_{kind}")
        if not f.exists():
            print(f"FAIL: run verify_apks.sh first (versioncode_{kind} missing)", file=sys.stderr)
            sys.exit(1)
        return int(f.read_text().strip())

    dist = Path("dist")
    apk_arm64 = dist / f"Dazed-{version}-arm64-v8a.apk"
    apk_armv7 = dist / f"Dazed-{version}-armeabi-v7a.apk"
    apk_x8664 = dist / f"Dazed-{version}-x86_64.apk"  # R-14
    for p in (apk_arm64, apk_armv7, apk_x8664):
        if not p.exists():
            print(f"FAIL: missing {p}", file=sys.stderr)
            return 1

    # release notes -> notes field
    notes = (dist / "release_notes.md").read_text(encoding="utf-8").strip() if (dist / "release_notes.md").exists() else ""

    manifest = {
        "manifestVersion": SCHEMA["manifestVersion"],
        "version": version,
        "versionCode": base_version_code,
        "packageId": "io.github.oustery.dazed",
        "minSdk": 24,
        "releaseDate": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "notes": notes[:2000],
        "apks": {
            "arm64-v8a": {
                "fileName": apk_arm64.name,
                "sizeBytes": apk_arm64.stat().st_size,
                "sha256": sha256_of(apk_arm64),
                "versionCode": recorded("arm64"),
            },
            "armeabi-v7a": {
                "fileName": apk_armv7.name,
                "sizeBytes": apk_armv7.stat().st_size,
                "sha256": sha256_of(apk_armv7),
                "versionCode": recorded("armv7"),
            },
            # R-14: ветка архитектуры для эмуляторов и Chromebook.
            "x86_64": {
                "fileName": apk_x8664.name,
                "sizeBytes": apk_x8664.stat().st_size,
                "sha256": sha256_of(apk_x8664),
                "versionCode": recorded("x86_64"),
            },
        },
    }
    json.dump(manifest, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
