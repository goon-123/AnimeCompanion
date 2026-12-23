#!/usr/bin/env python3
"""Prints the job matrix for the simulator tests.

--tests names test classes, or Class/testName, from AnimeCompanionUITests or
MangaRuntimeTests. They are split into balanced shards for each device. Without
it, --full lists every scope in check-simulator.sh. Neither gives no jobs.
"""
import argparse
import json
import re
from pathlib import Path

# Kept in step with the scopes in check-simulator.sh.
FULL = ["reader", "customization", "visuals", "news", "explore", "presentation", "schedule", "focused", "layout", "full"]
NAME = re.compile(r"^[A-Za-z]\w*(/[A-Za-z]\w*)?$")


def catalog(root):
    """Class name -> (target, number of tests)."""
    found = {}
    for target, folders in {
        "AnimeCompanionUITests": ["AnimeCompanionUITests"],
        "MangaRuntimeTests": ["MangaRuntimeTests", "SpotlightRuntimeTests", "DeviceSyncRuntimeTests"],
    }.items():
        for folder in folders:
            for path in sorted((root / "Tests" / folder).glob("*.swift")):
                current = None
                for line in path.read_text().splitlines():
                    if match := re.search(r"\bclass (\w+)\s*:\s*XCTestCase", line):
                        current = match[1]
                        found[current] = [target, 0]
                    elif current and re.search(r"\bfunc test\w*\s*\(", line):
                        found[current][1] += 1
    return found


def shards(tests, count, known):
    weights = []
    for test in dict.fromkeys(tests):
        name = test.split("/")[0]
        if not NAME.match(test) or name not in known:
            raise SystemExit(f"Unknown test: {test}")
        target, size = known[name]
        weights.append((1 if "/" in test else max(size, 1), f"{target}/{test}"))
    groups = [[0, []] for _ in range(min(count, len(weights)))]
    for weight, test in sorted(weights, key=lambda item: (-item[0], item[1])):
        lightest = min(groups, key=lambda group: group[0])
        lightest[0] += weight
        lightest[1].append(test)
    return [group[1] for group in groups]


def plan(root, tests, full, devices, count):
    jobs = []
    if tests:
        for number, group in enumerate(shards(tests, count, catalog(root)), 1):
            for device in devices:
                jobs.append({"name": f"{device} {number}", "slug": f"{device}-{number}", "device": device,
                             "scope": "custom", "tests": " ".join(group)})
    elif full:
        for scope in FULL:
            for device in devices:
                jobs.append({"name": f"{scope} {device}", "slug": f"{scope}-{device}", "device": device, "scope": scope, "tests": ""})
        if "iphone" in devices:
            jobs.append({"name": "explore-fixes iphone", "slug": "explore-fixes-iphone", "device": "iphone",
                         "scope": "explore-fixes", "tests": ""})
    return jobs


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tests", default="")
    parser.add_argument("--full", default="false")
    parser.add_argument("--devices", default="iphone ipad")
    parser.add_argument("--shards", default="2")
    args = parser.parse_args()
    devices = args.devices.split()
    if not devices or set(devices) - {"iphone", "ipad"}:
        raise SystemExit("Devices must be iphone, ipad or both")
    count = int(args.shards)
    if not 1 <= count <= 6:
        raise SystemExit("Use 1 to 6 shards")
    jobs = plan(Path(__file__).resolve().parent.parent, args.tests.split(), args.full == "true", devices, count)
    print("matrix=" + json.dumps({"include": jobs}, separators=(",", ":")))
    print("any=" + ("true" if jobs else "false"))


if __name__ == "__main__":
    main()
