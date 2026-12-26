import importlib.util
import pathlib
import plistlib
import tempfile
import unittest

PATH = pathlib.Path(__file__).resolve().parents[1] / "no-test-recording.py"
SPEC = importlib.util.spec_from_file_location("no_test_recording", PATH)
script = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(script)


class NoTestRecordingTests(unittest.TestCase):
    def check(self, plan, read):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "a.xctestrun"
            path.write_bytes(plistlib.dumps(plan))
            script.main(str(path))
            changed = plistlib.loads(path.read_bytes())
        for target in read(changed):
            self.assertEqual(target["PreferredScreenCaptureFormat"], "screenshots")
            self.assertEqual(target["SystemAttachmentLifetime"], "keepNever")
            self.assertEqual(target["TestBundlePath"], "x")
        return changed

    def test_one_target_a_key(self):
        changed = self.check({"UITests": {"TestBundlePath": "x"}, "__xctestrun_metadata__": {"FormatVersion": 1}}, lambda p: [p["UITests"]])
        self.assertEqual(changed["__xctestrun_metadata__"], {"FormatVersion": 1})

    def test_targets_in_configurations(self):
        self.check({"TestConfigurations": [{"TestTargets": [{"TestBundlePath": "x"}, {"TestBundlePath": "x"}]}]},
                   lambda p: p["TestConfigurations"][0]["TestTargets"])


if __name__ == "__main__":
    unittest.main()
