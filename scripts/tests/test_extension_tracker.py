import copy
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import extension_tracker as tracker
import publish_test_build as publisher

PREFIX = "eu.kanade.tachiyomi.extension."
SHA = "a" * 40
GET_DATE = ["Lokhttp3/Headers;", "getDate", "(Ljava/lang/String;)Ljava/util/Date;"]


def package(name, operations=None, process="completed", **extra):
    operations = [{"op": "popular", "status": "ownedResponseAccepted"}] if operations is None else operations
    return {"package": PREFIX + name, "displayName": name, "version": "1.6.1", "inventoryStatus": "complete",
            "declaredSources": [{}], "probe": {"operations": operations, "processStatus": process}, **extra}


def missing(op="popular"):
    return {"op": op, "status": "runtimeAPIError", "apiClass": "okhttp3.Headers.getDate", "missingMethod": GET_DATE}


def checked(*packages):
    return tracker.validate(tracker.summarize(
        {"catalogRef": SHA, "runtimeRevision": SHA, "packages": list(packages)}))


class FakeGitHub:
    def __init__(self):
        self.issues, self.comments = [], []

    def __call__(self, path, *arguments, body=None):
        if "/issues?" in path:
            return [i for i in self.issues if i["state"] == "open"]
        if path.endswith("/comments"):
            return self.comments.append((path, body["body"]))
        if arguments:
            issue = next(i for i in self.issues if i["number"] == int(path.rsplit("/", 1)[1]))
            return issue.update(body)
        self.issues.append({**body, "number": len(self.issues) + 1, "state": "open"})
        return self.issues[-1]


class TrackerTests(unittest.TestCase):
    filler = [package(f"en.filler{n}") for n in range(20)]

    def test_gap_opens_once_keeps_its_date_and_closes_when_fixed(self):
        github = FakeGitHub()
        broken = checked(package("all.reader", [missing("popular"), missing("search")]), *self.filler)
        first, fixed = tracker.merge({}, broken, "2026-01-01T00:00:00Z", 10, "1.0.0")
        tracker.sync_issues(first, fixed, "owner/app", github)
        self.assertEqual(len(github.issues), 1)
        self.assertIn("okhttp3.Headers.getDate", github.issues[0]["title"])
        self.assertEqual(github.issues[0]["assignees"], ["owner"])
        second, fixed = tracker.merge(first, broken, "2026-01-02T00:00:00Z", 11, "1.0.1")
        tracker.sync_issues(second, fixed, "owner/app", github)
        self.assertEqual(len(github.issues), 1)
        gap = second["gaps"]["okhttp3.Headers.getDate"]
        self.assertEqual((gap["since"][:10], gap["sinceBuild"], gap["issue"]), ("2026-01-01", 10, 1))
        self.assertEqual(gap["operations"], ["popular", "search"])
        third, fixed = tracker.merge(second, checked(package("all.reader"), *self.filler), "2026-01-03T00:00:00Z", 12, "1.0.2")
        tracker.sync_issues(third, fixed, "owner/app", github)
        self.assertEqual(github.issues[0]["state"], "closed")
        self.assertEqual(len(github.comments), 1)
        self.assertEqual((third["gaps"], third["fixed"][0]["issue"]), ({}, 1))
        self.assertEqual([day["broken"] for day in third["history"]], [1, 1, 0])

    def test_unchecked_extension_keeps_its_problem_open(self):
        first, _ = tracker.merge({}, checked(package("all.reader", [missing()]), *self.filler), "2026-01-01T00:00:00Z", 1, "1")
        for process, operations in (("timedOut", []), ("processFailure", [])):
            later, fixed = tracker.merge(first, checked(package("all.reader", operations, process), *self.filler),
                                         "2026-01-02T00:00:00Z", 1, "1")
            self.assertEqual(fixed, [])
            self.assertIn("okhttp3.Headers.getDate", later["gaps"])

    def test_failed_check_never_replaces_results(self):
        with self.assertRaisesRegex(ValueError, "keeping"):
            checked(*[package(f"en.a{n}", [], "timedOut") for n in range(5)], package("en.ok"))
        with self.assertRaises(ValueError):
            checked()

    def test_result_shape_is_checked(self):
        good = checked(package("all.reader", [missing()]), *self.filler)
        for change in ({"package": "../x"}, {"status": "clean"}, {"missing": {"a b\n@x": {"operations": [], "signatures": []}}}):
            bad = copy.deepcopy(good)
            bad["extensions"][0].update(change)
            with self.assertRaises(ValueError):
                tracker.validate(bad)

    def test_names_cannot_mention_link_or_break_the_table(self):
        name = "@someone [x](https://e.example) | `a`\n# b <img>"
        data, fixed = tracker.merge({}, checked(package("all.reader", [missing()], displayName=name), *self.filler),
                                    "2026-01-01T00:00:00Z", 1, "1")
        for text in (tracker.issue_body(data, "okhttp3.Headers.getDate"), tracker.readme(data)):
            self.assertNotIn("@someone", text)
            self.assertNotIn("](https", text)
            self.assertNotIn("<img", text.replace("\\<img", ""))
            self.assertNotIn("\n# b", text)

    def test_a_broken_runtime_opens_a_bounded_number_of_issues(self):
        github = FakeGitHub()
        rows = [package(f"en.x{n}", [{"op": "popular", "status": "runtimeAPIError", "apiClass": f"java.X{n}"}]) for n in range(30)]
        data, fixed = tracker.merge({}, checked(*rows), "2026-01-01T00:00:00Z", 1, "1")
        tracker.sync_issues(data, fixed, "owner/app", github)
        self.assertEqual(len(github.issues), tracker.MAX_NEW_ISSUES)
        tracker.sync_issues(data, fixed, "owner/app", github)
        self.assertEqual(len(github.issues), 2 * tracker.MAX_NEW_ISSUES)


class TestBuildTests(unittest.TestCase):
    request = {"version": "0.1.2", "build": "20", "fixed": ["java.X"], "changes": ["Reads X"], "check": ["Open X"]}

    def test_waits_for_the_check_of_this_build(self):
        request = publisher.parse_request(json.dumps(self.request))
        self.assertIn("not run", publisher.unconfirmed(request, None))
        self.assertIn("not run", publisher.unconfirmed(request, {"appBuild": 19, "gaps": {}}))
        self.assertIn("java.X", publisher.unconfirmed(request, {"appBuild": 20, "gaps": {"java.X": {}}}))
        self.assertIsNone(publisher.unconfirmed(request, {"appBuild": 20, "gaps": {"java.Y": {}}}))

    def test_request_needs_a_checklist(self):
        for change in ({"check": []}, {"changes": []}, {"build": "20; rm"}, {"fixed": "java.X"}):
            with self.assertRaises(ValueError):
                publisher.parse_request(json.dumps({**self.request, **change}))

    def test_every_required_job_must_pass(self):
        jobs = [{"name": name, "conclusion": "success"} for name in publisher.REQUIRED_JOBS]
        self.assertTrue(publisher.passed(jobs))
        self.assertFalse(publisher.passed(jobs[1:]))
        self.assertFalse(publisher.passed(jobs[1:] + [{**jobs[0], "conclusion": "failure"}]))

    def test_required_jobs_exist_in_the_build_workflow(self):
        text = (publisher.ROOT / ".github/workflows/ios-build.yml").read_text()
        for name in publisher.REQUIRED_JOBS - {"build"}:
            self.assertIn(f"name: {name}\n", text)


if __name__ == "__main__":
    unittest.main()
