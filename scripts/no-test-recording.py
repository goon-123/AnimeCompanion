#!/usr/bin/env python3
"""Turns off the video Xcode makes of every UI test.

Nobody watches it, and encoding it takes up to two of a hosted Mac's
processors, so taps are missed and tests run out of time. Pictures the tests
keep themselves (XCTAttachment) are not affected.
"""
import plistlib
import sys

SETTINGS = {"PreferredScreenCaptureFormat": "screenshots", "SystemAttachmentLifetime": "keepNever"}


def targets(plan):
    """Every test target of an .xctestrun file, in either of its two layouts."""
    if "TestConfigurations" in plan:
        return [target for one in plan["TestConfigurations"] for target in one.get("TestTargets", [])]
    return [value for key, value in plan.items() if not key.startswith("__") and isinstance(value, dict) and "TestBundlePath" in value]


def turn_off(plan):
    found = targets(plan)
    for target in found:
        target.update(SETTINGS)
    return len(found)


def main(path):
    with open(path, "rb") as file:
        plan = plistlib.load(file)
    count = turn_off(plan)
    with open(path, "wb") as file:
        plistlib.dump(plan, file)
    print(f"Automatic test recording is off for {count} test target{'' if count == 1 else 's'}")


if __name__ == "__main__":
    main(sys.argv[1])
