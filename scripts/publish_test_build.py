#!/usr/bin/env python3
"""Publish the IPA described by docs/releases/test-build.json as a prerelease.

Nothing is published until the build that carries that file passed its required
jobs and the extension tracker no longer finds the gaps the build claims to fix.
"""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
REQUEST = "docs/releases/test-build.json"
ARTIFACT = "AniNext-unsigned-IPA"
REQUIRED_JOBS = {
    "build", "Core regressions", "Apple encrypted startup cache regressions",
    "Build on-device manga runtime", "On-device extension runtime regressions",
    "Safari video detection and VidHub handoff",
}


def run(*command, check=True):
    done = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=False)
    if check and done.returncode:
        raise RuntimeError(f"{command[0]} {command[1]} failed: {done.stderr.strip()[:300]}")
    return done.stdout if done.returncode == 0 else None


def api(path):
    return json.loads(run("gh", "api", path))


def parse_request(text):
    request = json.loads(text)
    if not (re.fullmatch(r"\d+\.\d+\.\d+", request["version"]) and re.fullmatch(r"\d+", request["build"])):
        raise ValueError("Invalid test build version")
    for key in ("fixed", "changes", "check"):
        if not isinstance(request[key], list) or not all(isinstance(v, str) for v in request[key]):
            raise ValueError(f"Test build needs a list of texts in {key}")
    if not request["changes"] or not request["check"]:
        raise ValueError("Test build needs its changes and phone checklist")
    return request


def unconfirmed(request, tracker):
    """Why the tracker does not yet confirm this build, or None."""
    if not tracker or int(tracker["appBuild"]) < int(request["build"]):
        return "the extension check has not run on this build yet"
    still = [gap for gap in request["fixed"] if gap in tracker["gaps"]]
    return f"the extension check still finds {', '.join(still)}" if still else None


def passed(jobs):
    good = {job["name"] for job in jobs if job["conclusion"] == "success"}
    return REQUIRED_JOBS <= good


def notes(request, sha, digest):
    lines = ["**Test build.** Made automatically after AniNext's extension check found something missing. "
             "It passed the automated tests but has not been tried on an iPhone or iPad yet.", "",
             "## Changes", "", *[f"- {text}" for text in request["changes"]], "",
             "## Check on your phone", "", *[f"{n}. {text}" for n, text in enumerate(request["check"], 1)], "",
             "The IPA is unsigned: sign and install it the way you usually do.", "",
             f"Source: {sha}  ", f"SHA-256: `{digest}`"]
    return "\n".join(lines) + "\n"


def verify_ipa(path, request):
    with zipfile.ZipFile(path) as archive:
        if archive.testzip() is not None:
            raise ValueError("Damaged IPA")
        info = plistlib.loads(archive.read("Payload/AnimeCompanion.app/Info.plist"))
    found = (info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"])
    if found != ("com.animecompanion.ios", request["version"], request["build"]):
        raise ValueError(f"IPA does not match the test build: {found}")
    return hashlib.sha256(path.read_bytes()).hexdigest()


def built_run(repository, text):
    """The newest main build made from a commit with this exact request file."""
    listed = api(f"repos/{repository}/actions/workflows/ios-build.yml/runs?branch=main&status=completed&per_page=30")
    for item in listed["workflow_runs"]:
        if item["event"] not in ("push", "workflow_dispatch"):
            continue
        if run("git", "show", f"{item['head_sha']}:{REQUEST}", check=False) != text:
            continue
        jobs = api(f"repos/{repository}/actions/runs/{item['id']}/jobs?per_page=100")["jobs"]
        if passed(jobs):
            return item
    return None


def main():
    repository = os.environ["GITHUB_REPOSITORY"]
    path = ROOT / REQUEST
    if not path.exists():
        print("No test build requested.")
        return 0
    text = path.read_text()
    request = parse_request(text)
    tag = f"test-{request['version']}-b{request['build']}"
    if run("gh", "release", "view", tag, "--json", "tagName", check=False):
        print(f"{tag} is already published.")
        return 0
    run("git", "fetch", "origin", "extension-tracker-data", check=False)
    stored = run("git", "show", "origin/extension-tracker-data:data.json", check=False)
    tracker = json.loads(stored) if stored else None
    reason = unconfirmed(request, tracker)
    if reason:
        print(f"Not publishing {tag}: {reason}.")
        return 0
    item = built_run(repository, text)
    if not item:
        print(f"Not publishing {tag}: no finished build of it has passed.")
        return 0
    with tempfile.TemporaryDirectory() as folder:
        run("gh", "run", "download", str(item["id"]), "--name", ARTIFACT, "--dir", folder)
        packages = list(Path(folder).rglob("*.ipa"))
        if len(packages) != 1:
            raise ValueError("Expected one IPA")
        digest = verify_ipa(packages[0], request)
        ipa = packages[0].rename(Path(folder) / f"AniNext-{request['version']}-build{request['build']}-test-unsigned.ipa")
        (Path(folder) / "notes.md").write_text(notes(request, item["head_sha"], digest))
        url = run("gh", "release", "create", tag, str(ipa), "--target", item["head_sha"], "--prerelease",
                  "--title", f"Test build {request['version']} ({request['build']})",
                  "--notes-file", str(Path(folder) / "notes.md")).strip()
    print(url)
    # A comment on each fixed issue is what notifies the owner.
    issues = {gap["api"]: gap.get("issue") for gap in reversed(tracker.get("fixed", []))}
    for number in sorted({issues[gap] for gap in request["fixed"] if issues.get(gap)}):
        run("gh", "api", f"repos/{repository}/issues/{int(number)}/comments",
            "-f", f"body=The fix is in a test build, ready to install: {url}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
