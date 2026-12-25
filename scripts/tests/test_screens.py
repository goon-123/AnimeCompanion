import importlib.util
import json
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), ROOT / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


printer, reader = load("print-screens"), load("read-screens")


class ScreensTests(unittest.TestCase):
    def test_a_picture_survives_the_log(self):
        picture = bytes(range(256)) * 60
        log = "\n".join(f"2026-12-25T10:00:00.0000000Z {line}" for line in printer.lines("Home-1", picture) + printer.lines("Home-2", b"small"))
        self.assertEqual(reader.screens(log), {"Home-1": picture, "Home-2": b"small"})

    def test_a_picture_with_a_missing_part_is_left_out(self):
        lines = printer.lines("Home-1", bytes(9000))
        self.assertGreater(len(lines), 2)
        self.assertEqual(reader.screens("\n".join(lines[1:])), {})

    def test_names_come_from_the_test(self):
        with tempfile.TemporaryDirectory() as folder:
            folder = pathlib.Path(folder)
            (folder / "a.png").write_bytes(b"x")
            (folder / "b.txt").write_bytes(b"x")
            (folder / "manifest.json").write_text(json.dumps([{"attachments": [
                {"exportedFileName": "a.png", "suggestedHumanReadableName": "Edit Home_0_5D1C0F6E-1111-2222-3333-444455556666.png", "timestamp": 5},
                {"exportedFileName": "b.txt", "suggestedHumanReadableName": "Log"},
                {"exportedFileName": "gone.png", "suggestedHumanReadableName": "Gone"}]}]))
            self.assertEqual([(when, name) for when, name, _ in printer.pictures(folder)], [(5, "Edit-Home")])

    def test_a_run_without_pictures_prints_nothing(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(list(printer.pictures(pathlib.Path(folder))), [])


if __name__ == "__main__":
    unittest.main()
