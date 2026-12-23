import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("ui_test_plan", ROOT / "scripts/ui-test-plan.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class UITestPlanTests(unittest.TestCase):
    def test_every_named_test_runs_once_on_each_device(self):
        names = ["WebtoonReaderUITests", "SaveSeriesUITests", "MangaBrowsingUITests", "AppSmokeTests/testX"]
        jobs = module.plan(ROOT, names, False, ["iphone", "ipad"], 2)
        for device in ("iphone", "ipad"):
            run = sorted(test for job in jobs if job["device"] == device for test in job["tests"].split())
            self.assertEqual(run, sorted("AnimeCompanionUITests/" + name for name in names))
        self.assertEqual(len({job["slug"] for job in jobs}), 4)

    def test_unknown_tests_stop_the_run(self):
        for name in ("NoSuchTests", "WebtoonReaderUITests;ls"):
            with self.assertRaises(SystemExit):
                module.plan(ROOT, [name], False, ["iphone"], 2)

    def test_full_lists_scopes_the_script_accepts(self):
        script = (ROOT / "scripts/check-simulator.sh").read_text()
        jobs = module.plan(ROOT, [], True, ["iphone", "ipad"], 2)
        for scope in {job["scope"] for job in jobs}:
            self.assertRegex(script, rf"\b{scope}\b")
        self.assertEqual(module.plan(ROOT, [], False, ["iphone"], 2), [])


if __name__ == "__main__":
    unittest.main()
