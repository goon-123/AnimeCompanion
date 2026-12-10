#!/usr/bin/env python3
"""Compact the catalog compatibility matrix into the app's bundled badge data.

Input: build/manga-audit/compatibility-matrix.json from
audit-manga-compatibility.py. Output: App/MangaCompatibility.json, read by
MangaCompatibilityReport. Only package names, versions, public source IDs,
statuses and public host API names are written.
"""
import argparse
import datetime
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
STATUS = {"verified": "tested", "partial": "partial", "unsupported": "issue"}
RANK = {"tested": 0, "partial": 1, "earlier": 2, "issue": 3}
PACKAGE = re.compile(r"^[A-Za-z0-9_.]{1,200}$")
SOURCE_ID = re.compile(r"^-?[0-9]{1,20}$")
API = re.compile(r"^[A-Za-z0-9_$/.;() \[<>-]{1,200}$")


def compact(matrix):
    packages = {}
    for row in matrix["rows"]:
        status = STATUS.get(row["status"])
        if status is None and row.get("historicalEvidence"):
            status = "earlier"
        source, package = row.get("sourceID"), row["package"]
        if status is None or not source or not SOURCE_ID.match(str(source)) or not PACKAGE.match(package):
            continue
        entry = packages.setdefault(package, {"version": row["version"], "sources": {}})
        current = entry["sources"].get(str(source))
        if current is None or RANK[status] < RANK[current]:
            entry["sources"][str(source)] = status
        if status == "issue":
            gaps = entry.setdefault("gaps", [])
            for gap in row.get("runtimeGaps", []):
                if API.match(gap) and gap not in gaps and len(gaps) < 4:
                    gaps.append(gap)
    return {
        "schemaVersion": 1,
        "catalogRef": matrix["catalogRef"],
        "generated": datetime.date.today().isoformat(),
        "packages": dict(sorted(packages.items())),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--matrix", type=Path, default=ROOT / "build/manga-audit/compatibility-matrix.json")
    parser.add_argument("--output", type=Path, default=ROOT / "App/MangaCompatibility.json")
    args = parser.parse_args()
    matrix = json.loads(args.matrix.read_text())
    if matrix.get("scope") != "entireCatalog":
        parser.error("Export only an entire-catalog audit")
    report = compact(matrix)
    args.output.write_text(json.dumps(report, separators=(",", ":"), sort_keys=False) + "\n")
    counts = {}
    for entry in report["packages"].values():
        for status in entry["sources"].values():
            counts[status] = counts.get(status, 0) + 1
    print(json.dumps({"packages": len(report["packages"]), "sourceStatuses": counts}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
