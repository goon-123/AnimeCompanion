#!/usr/bin/env python3
"""Daily extension tracker: turns an offline audit into a page, issues and history.

  summarize  audit report -> small, validated result (runs beside extension code)
  update     result + yesterday's data -> data.json, README.md, index.html, issues

The audit never contacts a manga website, so "clean" means no missing runtime
support was seen on test pages. It never means that the website works.
See docs/extension-tracker/README.md.
"""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
API = re.compile(r"[A-Za-z0-9_$.<>-]{1,240}")
PACKAGE = re.compile(r"eu\.kanade\.tachiyomi\.extension\.[A-Za-z0-9_.]{1,120}")
SHA = re.compile(r"[0-9a-f]{40}")
OPERATIONS = {"inspect", "settings", "popular", "latest", "search", "book", "pages", "image", "filters"}
STATUSES = {"broken", "clean", "unchecked"}
LABEL = "extension-tracker"
DECODE_GAP = "dexvm.InterpreterDecode"
# A runtime that breaks everywhere must not open hundreds of issues at once.
MAX_NEW_ISSUES = 10
HISTORY_DAYS = 90
# Fewer results than this means the check itself went wrong.
MINIMUM_CHECKED_SHARE = 0.9


def dotted(descriptor):
    return descriptor.removeprefix("L").removesuffix(";").replace("/", ".")


def gap_of(operation):
    """(readable API, exact signature) an operation stopped on, or None."""
    if operation.get("missingMethod"):
        owner, name, signature = operation["missingMethod"]
        return f"{dotted(owner)}.{name}", " ".join((owner, name, signature))
    if operation.get("missingClass"):
        return dotted(operation["missingClass"]), operation["missingClass"]
    if operation.get("status") == "runtimeAPIError" and operation.get("apiClass"):
        return operation["apiClass"], operation["apiClass"]
    if operation.get("status") == "interpreterDecodeError":
        return DECODE_GAP, DECODE_GAP
    return None


def plain(text, limit=120):
    """Catalog names are other people's text: keep one harmless line."""
    text = "".join(c if c.isprintable() else " " for c in str(text))
    return " ".join(text.split())[:limit]


def summarize(report):
    extensions = []
    for row in report["packages"]:
        probe = row.get("probe", {})
        operations = probe.get("operations", [])
        missing = {}
        for operation in operations:
            gap = gap_of(operation)
            if gap and API.fullmatch(gap[0]):
                found = missing.setdefault(gap[0], {"operations": set(), "signatures": set()})
                found["operations"].add(operation["op"])
                found["signatures"].add(gap[1])
        checked = (row.get("inventoryStatus") == "complete" and operations
                   and probe.get("processStatus") == "completed")
        extensions.append({
            "package": row["package"], "name": plain(row.get("displayName") or row["package"]),
            "version": plain(row.get("version", ""), 40), "adult": bool(row.get("adult")),
            "sources": len(row.get("declaredSources", [])),
            "status": "broken" if missing else "clean" if checked else "unchecked",
            "missing": {api: {key: sorted(values) for key, values in found.items()}
                        for api, found in sorted(missing.items())},
        })
    return {"catalogRef": report["catalogRef"], "runtimeRevision": report["runtimeRevision"],
            "extensions": extensions}


def validate(result):
    """The result comes from the job that ran extension code: trust its shape only once checked."""
    if not SHA.fullmatch(result["catalogRef"]) or not SHA.fullmatch(result["runtimeRevision"]):
        raise ValueError("Unexpected revision in the check result")
    seen = set()
    for item in result["extensions"]:
        if not PACKAGE.fullmatch(item["package"]) or item["package"] in seen:
            raise ValueError("Unexpected package in the check result")
        seen.add(item["package"])
        if item["status"] not in STATUSES or (item["status"] == "broken") != bool(item["missing"]):
            raise ValueError("Unexpected status in the check result")
        item["name"], item["version"] = plain(item["name"]), plain(item["version"], 40)
        item["adult"], item["sources"] = bool(item["adult"]), int(item["sources"])
        for api, found in item["missing"].items():
            if not API.fullmatch(api) or not set(found["operations"]) <= OPERATIONS:
                raise ValueError("Unexpected API in the check result")
            found["signatures"] = [plain(s, 600).replace("`", "'") for s in found["signatures"]][:10]
    checked = sum(item["status"] != "unchecked" for item in result["extensions"])
    if not seen or checked < MINIMUM_CHECKED_SHARE * len(seen):
        raise ValueError(f"Only {checked} of {len(seen)} extensions were checked; keeping yesterday's results")
    return result


def merge(previous, result, now, build, version):
    """Today's data: when each gap began, what is new and what got fixed."""
    before = {item["package"]: item for item in previous.get("extensions", [])}
    old_gaps = previous.get("gaps", {})
    extensions, gaps = [], {}
    for item in sorted(result["extensions"], key=lambda e: (e["name"].casefold(), e["package"])):
        item = {**item}
        earlier = before.get(item["package"], {})
        if item["status"] == "unchecked" and earlier.get("missing"):
            # Not checked today: a known problem is still a known problem.
            item.update(status="broken", missing=earlier["missing"], notRechecked=True)
        if item["status"] == "broken":
            item["since"] = earlier.get("since") if earlier.get("missing") else None
            item["since"] = item["since"] or now
        for api, found in item["missing"].items():
            gap = gaps.setdefault(api, {
                "since": old_gaps.get(api, {}).get("since", now),
                "sinceBuild": old_gaps.get(api, {}).get("sinceBuild", build),
                "issue": old_gaps.get(api, {}).get("issue"),
                "operations": set(), "signatures": set(), "packages": []})
            gap["operations"].update(found["operations"])
            gap["signatures"].update(found["signatures"])
            gap["packages"].append(item["package"])
        extensions.append(item)
    for gap in gaps.values():
        gap["operations"], gap["signatures"] = sorted(gap["operations"]), sorted(gap["signatures"])
    fixed_now = [{"api": api, "at": now, "build": build, "issue": gap.get("issue"),
                  "packages": gap["packages"]}
                 for api, gap in old_gaps.items() if api not in gaps]
    counts = {status: sum(item["status"] == status for item in extensions) for status in sorted(STATUSES)}
    counts["total"] = len(extensions)
    day = {"at": now, "build": build, "broken": counts["broken"], "total": counts["total"]}
    history = [h for h in previous.get("history", []) if h["at"][:10] != now[:10]]
    return {
        "schemaVersion": 1, "checkedAt": now, "appVersion": version, "appBuild": build,
        "catalogRef": result["catalogRef"], "runtimeRevision": result["runtimeRevision"],
        "counts": counts, "gaps": dict(sorted(gaps.items())), "extensions": extensions,
        "fixed": (fixed_now + previous.get("fixed", []))[:60],
        "history": (history + [day])[-HISTORY_DAYS:],
    }, fixed_now


def markdown(text):
    """Names cannot link, mention anyone or start markup."""
    return re.sub(r"([\\`*_{}\[\]<>()#|~!])", r"\\\1", text).replace("@", "@\u200b").replace("://", ":\u200b//")


def extension_lines(data, packages):
    named = {item["package"]: item for item in data["extensions"]}
    return [f"- {markdown(named[p]['name'])} {markdown(named[p]['version'])} (`{p}`)" for p in packages]


def issue_marker(api):
    return f"<!-- extension-tracker: {api} -->"


def issue_body(data, api):
    gap = data["gaps"][api]
    packages = gap["packages"]
    lines = [issue_marker(api),
             f"The daily offline check found that AniNext's runtime does not support `{api}`.", "",
             f"**Extensions that stop on it ({len(packages)})**", "",
             *extension_lines(data, packages[:60])]
    if len(packages) > 60:
        lines.append(f"- and {len(packages) - 60} more")
    lines += ["", "**Details**", "",
              f"- First seen: {gap['since'][:10]}, build {gap['sinceBuild']}",
              f"- Steps: {', '.join(gap['operations'])}",
              *[f"- Exact call: `{s}`" for s in gap["signatures"]], "",
              "This is AniNext's to fix, not the extension's or the website's. "
              "The issue closes itself when a later check gets past this point."]
    return "\n".join(lines)


def github(*arguments, body=None):
    command = ["gh", "api", *arguments]
    if body is not None:
        command += ["--input", "-"]
    done = subprocess.run(command, input=json.dumps(body) if body is not None else None,
                          capture_output=True, text=True, check=False)
    if done.returncode:
        raise RuntimeError(f"gh api {arguments[0]} failed: {done.stderr.strip()[:300]}")
    return json.loads(done.stdout) if done.stdout.strip() else None


def sync_issues(data, fixed_now, repository, call=github):
    """One open issue per missing API: opened, kept current and closed here."""
    base = f"repos/{repository}"
    owner = repository.split("/")[0]
    existing = {}
    for page in range(1, 11):
        rows = call(f"{base}/issues?labels={LABEL}&state=open&per_page=100&page={page}")
        for row in rows:
            match = re.match(r"<!-- extension-tracker: (\S+) -->", row.get("body") or "")
            if match and "pull_request" not in row:
                existing[match[1]] = row
        if len(rows) < 100:
            break
    created = 0
    widest_first = sorted(data["gaps"], key=lambda api: (-len(data["gaps"][api]["packages"]), api))
    for api in widest_first:
        body = issue_body(data, api)
        if api in existing:
            data["gaps"][api]["issue"] = existing[api]["number"]
            if existing[api]["body"].replace("\r\n", "\n") != body:
                call(f"{base}/issues/{existing[api]['number']}", "-X", "PATCH", body={"body": body})
        elif created < MAX_NEW_ISSUES:
            count = len(data["gaps"][api]["packages"])
            issue = call(f"{base}/issues", body={
                "title": f"Missing in AniNext: {api} ({count} extension{'' if count == 1 else 's'})",
                "body": body, "labels": [LABEL], "assignees": [owner]})
            data["gaps"][api]["issue"] = issue["number"]
            created += 1
        else:
            data["gaps"][api]["issue"] = None
    fixed = {gap["api"]: gap for gap in fixed_now}
    for api, row in existing.items():
        if api in data["gaps"]:
            continue
        if api in fixed:
            fixed[api]["issue"] = row["number"]
        call(f"{base}/issues/{row['number']}/comments", body={"body":
             f"The check on {data['checkedAt'][:10]} no longer stops on `{api}` with the code of "
             f"build {data['appBuild']}, or the extensions that used it changed. Closing."})
        call(f"{base}/issues/{row['number']}", "-X", "PATCH",
             body={"state": "closed", "state_reason": "completed"})


def readme(data):
    counts = data["counts"]
    lines = ["# AniNext extension tracker", "",
             f"Checked {data['checkedAt'][:10]} with the code of AniNext {data['appVersion']} "
             f"(build {data['appBuild']}).", "",
             f"**{counts['broken']} of {counts['total']}** extensions stop on something AniNext is missing.", ""]
    if data["gaps"]:
        lines += ["| Missing in AniNext | Extensions | Since | Issue |", "|---|---|---|---|"]
        named = {item["package"]: item for item in data["extensions"]}
        for api, gap in sorted(data["gaps"].items(), key=lambda g: (-len(g[1]["packages"]), g[0])):
            shown = [markdown(named[p]["name"]) for p in gap["packages"] if not named[p]["adult"]]
            rest = len(gap["packages"]) - len(shown[:8])
            names = ", ".join(shown[:8]) + (f"{' and ' if shown else ''}{rest} {'more' if len(shown) > 8 else 'adult'}" if rest else "")
            issue = f"#{gap['issue']}" if gap["issue"] else ""
            lines.append(f"| `{api}` | {names} | {gap['since'][:10]} | {issue} |")
        lines.append("")
    lines += ["The check runs each extension on made-up pages and never contacts a manga website. "
              "An extension that isn't listed had no problem found here; its website can still be "
              "down, changed or behind a verification page.", ""]
    return "\n".join(lines)


def app_version(root=ROOT):
    text = (root / "project.yml").read_text()
    version = re.search(r"^\s*MARKETING_VERSION: '?([0-9.]+)'?\s*$", text, re.MULTILINE)
    build = re.search(r"^\s*CURRENT_PROJECT_VERSION: '?([0-9]+)'?\s*$", text, re.MULTILINE)
    return version[1], int(build[1])


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    command = commands.add_parser("summarize")
    command.add_argument("report", type=Path)
    command.add_argument("output", type=Path)
    command = commands.add_parser("update")
    command.add_argument("result", type=Path)
    command.add_argument("site", type=Path, help="Folder with the previous data.json; updated in place")
    command.add_argument("--build", type=int, required=True)
    command.add_argument("--version", required=True)
    command.add_argument("--issues", metavar="OWNER/REPO", help="Also open, update and close issues")
    args = parser.parse_args(arguments)
    if args.command == "summarize":
        result = summarize(json.loads(args.report.read_text()))
        args.output.write_text(json.dumps(result, sort_keys=True) + "\n")
        print(json.dumps({s: sum(e["status"] == s for e in result["extensions"]) for s in sorted(STATUSES)}))
        return 0
    result = validate(json.loads(args.result.read_text()))
    if not re.fullmatch(r"[0-9.]{1,20}", args.version):
        parser.error("Unexpected version")
    stored = args.site / "data.json"
    previous = json.loads(stored.read_text()) if stored.exists() else {}
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    data, fixed_now = merge(previous, result, now, args.build, args.version)
    if args.issues:
        sync_issues(data, fixed_now, args.issues)
    args.site.mkdir(parents=True, exist_ok=True)
    stored.write_text(json.dumps(data, sort_keys=True, ensure_ascii=False, indent=0) + "\n")
    text = readme(data)
    (args.site / "README.md").write_text(text)
    shutil.copyfile(ROOT / "docs/extension-tracker/index.html", args.site / "index.html")
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as stream:
            stream.write(text)
    print(json.dumps({"counts": data["counts"], "gaps": sorted(data["gaps"]),
                      "fixed": [gap["api"] for gap in fixed_now]}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
