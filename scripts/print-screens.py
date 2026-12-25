#!/usr/bin/env python3
"""Prints a UI test run's pictures into the job log, small, as text.

A log can be read where the uploaded result can't. Run on the Mac after
`xcresulttool export attachments`; `scripts/read-screens.py` turns the log back
into pictures.

    print-screens.py <folder with manifest.json> [width]
"""
import base64
import json
import pathlib
import re
import subprocess
import sys
import tempfile

LINE = 4000


def pictures(folder):
    """(name, file) for every exported picture, in the order they were taken."""
    manifest = folder / "manifest.json"
    if not manifest.exists():
        return
    for test in json.loads(manifest.read_text()):
        for item in test.get("attachments", []):
            path = folder / item.get("exportedFileName", "")
            if path.suffix.lower() not in (".png", ".jpg", ".jpeg", ".heic") or not path.is_file():
                continue
            # "Home-1_0_5D1C….png": the test's own name, a counter, an identifier.
            name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(\.\w+)?$", "", item.get("suggestedHumanReadableName") or path.stem)
            yield item.get("timestamp") or 0, re.sub(r"[^A-Za-z0-9-]+", "-", name).strip("-") or "Screen", path


def lines(name, data):
    text = base64.b64encode(data).decode()
    parts = [text[start:start + LINE] for start in range(0, len(text), LINE)]
    return [f"SCREEN {name} {index + 1}/{len(parts)} {part}" for index, part in enumerate(parts)]


def main():
    folder = pathlib.Path(sys.argv[1])
    width = sys.argv[2] if len(sys.argv) > 2 else "560"
    used = {}
    with tempfile.TemporaryDirectory() as scratch:
        for _, name, path in sorted(pictures(folder), key=lambda item: item[0]):
            used[name] = used.get(name, 0) + 1
            if used[name] > 1:
                name = f"{name}-{used[name]}"
            small = pathlib.Path(scratch) / f"{name}.jpg"
            done = subprocess.run(["sips", "--resampleWidth", width, "-s", "format", "jpeg", "-s", "formatOptions", "50", str(path), "--out", str(small)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if done.returncode == 0 and small.is_file():
                print("\n".join(lines(name, small.read_bytes())), flush=True)


if __name__ == "__main__":
    main()
