#!/usr/bin/env python3
"""Turns the pictures `print-screens.py` wrote into a job log back into files.

    gh api repos/<owner>/<repo>/actions/jobs/<id>/logs > job.log
    read-screens.py job.log <folder>
"""
import base64
import binascii
import pathlib
import re
import sys

ENTRY = re.compile(r"SCREEN ([A-Za-z0-9-]+) (\d+)/(\d+) ([A-Za-z0-9+/=]+)\s*$")


def screens(text):
    """{name: picture}. A picture with a missing part is left out."""
    parts, totals = {}, {}
    for line in text.splitlines():
        found = ENTRY.search(line)
        if found:
            name, index, total, data = found.groups()
            parts.setdefault(name, {})[int(index)] = data
            totals[name] = int(total)
    result = {}
    for name, found in parts.items():
        if len(found) == totals[name]:
            try:
                result[name] = base64.b64decode("".join(found[index] for index in sorted(found)), validate=True)
            except binascii.Error:
                continue
    return result


def main():
    folder = pathlib.Path(sys.argv[2])
    folder.mkdir(parents=True, exist_ok=True)
    for name, data in screens(pathlib.Path(sys.argv[1]).read_text(errors="replace")).items():
        (folder / f"{name}.jpg").write_bytes(data)
        print(name, len(data))


if __name__ == "__main__":
    main()
