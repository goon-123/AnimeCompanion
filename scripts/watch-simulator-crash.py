#!/usr/bin/env python3
"""Preserve a fresh target-app crash and stop a stuck XCTest launch promptly."""
import json
import os
from pathlib import Path
import shutil
import signal
import sys
import time

process, device, output = int(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
started = time.time()
roots = [Path.home() / "Library/Logs/DiagnosticReports",
         Path.home() / f"Library/Developer/CoreSimulator/Devices/{device}/data/Library/Logs/CrashReporter"]
while True:
    try:
        os.kill(process, 0)
    except ProcessLookupError:
        break
    for root in roots:
        for report in root.glob("AnimeCompanion-*.ips"):
            try:
                if report.stat().st_mtime < started:
                    continue
                output.mkdir(parents=True, exist_ok=True)
                shutil.copy2(report, output / report.name)
                text = report.read_text()
                decoder = json.JSONDecoder()
                header, end = decoder.raw_decode(text)
                remaining = text[end:].strip()
                crash = decoder.raw_decode(remaining)[0] if remaining else header
                summary = {key: crash.get(key) for key in ("procName", "exception", "termination", "asi")}
                print("Target app crashed during native verification: " + json.dumps(summary), flush=True)
                # The crashing thread's frames, so the cause shows in the job log.
                images = crash.get("usedImages") or []
                for thread in crash.get("threads") or []:
                    if not thread.get("triggered"):
                        continue
                    for index, frame in enumerate((thread.get("frames") or [])[:40]):
                        image = images[frame["imageIndex"]].get("name", "?") if 0 <= frame.get("imageIndex", -1) < len(images) else "?"
                        print(f"  {index:2} {image}  {frame.get('symbol', hex(frame.get('imageOffset', 0)))}", flush=True)
                os.kill(process, signal.SIGTERM)
                raise SystemExit(1)
            except (OSError, ValueError):
                # A report may still be being written. Inspect it on the next pass.
                continue
    time.sleep(2)
