#!/usr/bin/env python3
"""Move one runtime test fixture to a newer extension APK.

Usage:
  python3 scripts/move-manga-fixture-pin.py OLD_NAME NEW_APK_PATH NEW_URL

OLD_NAME      file name now pinned, e.g. tachiyomi-en.toonily-v1.6.72.apk
NEW_APK_PATH  the newer APK, downloaded from the Keiyoushi release named by NEW_URL
NEW_URL       its release URL (the catalog's apk URL for that version)

It replaces the pinned copy in Tools/MangaRuntime/test-support/pinned-apks,
the checksum in scripts/test-manga-runtime.sh, the inventory entry in
Tools/MangaRuntime/support/compatibility-fixtures.json, and every reference in
the Rust and Swift runtime tests and the audit script tests. Then run the runtime suite: a newer version
often changes requests or markup, so tests and owned fixtures may need edits.
"""
import hashlib
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main(old: str, apk_path: str, url: str) -> None:
    src = pathlib.Path(apk_path)
    new = src.name
    digest = hashlib.sha256(src.read_bytes()).hexdigest()

    pinned = ROOT / "Tools/MangaRuntime/test-support/pinned-apks"
    shutil.copy(src, pinned / new)
    if old != new and (pinned / old).exists():
        (pinned / old).unlink()

    inventory = ROOT / "Tools/MangaRuntime/support/compatibility-fixtures.json"
    fixtures = json.loads(inventory.read_text())
    entry = next(f for f in fixtures["fixtures"] if f["name"] == old)
    entry.update(name=new, sha256=digest, url=url)
    inventory.write_text(json.dumps(fixtures, indent=2, ensure_ascii=False) + "\n")

    script = ROOT / "scripts/test-manga-runtime.sh"
    text, count = re.subn(r"'" + re.escape(old) + r"': '[0-9a-f]{64}'", f"'{new}': '{digest}'", script.read_text())
    if count != 1:
        sys.exit(f"{old} is not in the checksum list of {script}")
    script.write_text(text)

    tests = (
        list((ROOT / "Tools/MangaRuntime/src").glob("*.rs"))
        + list((ROOT / "Tests/MangaRuntimeTests").glob("*.swift"))
        + list((ROOT / "scripts/tests").glob("*.py"))
    )
    for path in tests:
        text = path.read_text()
        if old in text:
            path.write_text(text.replace(old, new))
            print("updated", path.relative_to(ROOT))
    print("moved", old, "->", new)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
