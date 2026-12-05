"""Meaningful checks for untrusted metadata, inheritance and evidence boundaries."""
import importlib.util
import hashlib
import json
import os
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from manga_audit.dex import Dex, DexError, apk_inventory, unmatched_references
from manga_audit.report import cell, fixture_evidence, passing_tests, group_gaps
from manga_audit.runtime import classify
from manga_audit.matrix import make_matrix, render_html, render_csv, write_matrix
from manga_audit.dependencies import dependency_families, dependency_summary
from manga_audit import catalog

spec = importlib.util.spec_from_file_location("audit_cli", ROOT / "scripts/audit-manga-compatibility.py")
cli = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cli)


def owned_dex():
    strings = ["Lowned/Guest;", "Ljava/lang/Object;", "V", "call", "<init>"]
    header = bytearray(112)
    strings_off = 112
    types_off = strings_off + len(strings) * 4
    protos_off = types_off + 12
    methods_off = protos_off + 12
    classes_off = methods_off + 16
    class_data_off = classes_off + 32
    class_data = bytes([0, 0, 0, 1, 1, 0x81, 0x08, 0])
    data = bytearray(class_data)
    offsets = []
    for value in strings:
        offsets.append(class_data_off + len(data))
        data += bytes([len(value)]) + value.encode() + b"\0"
    header[:8] = b"dex\n035\0"
    struct.pack_into("<III", header, 32, class_data_off + len(data), 112, 0x12345678)
    for location, count, offset in [
        (56, len(strings), strings_off), (64, 3, types_off), (72, 1, protos_off),
        (80, 0, 0), (88, 2, methods_off), (96, 1, classes_off),
    ]:
        struct.pack_into("<II", header, location, count, offset)
    return bytes(header) + b"".join(struct.pack("<I", x) for x in offsets) + struct.pack(
        "<III", 0, 1, 2) + struct.pack("<III", 2, 2, 0) + struct.pack(
        "<HHIHHI", 1, 0, 4, 0, 0, 3) + struct.pack(
        "<8I", 0, 0x401, 1, 0, 0xFFFFFFFF, 0, class_data_off, 0) + data


class DexInventoryTests(unittest.TestCase):
    def test_declarations_descriptors_and_external_constructor_are_distinct(self):
        value = Dex(owned_dex()).inventory()
        self.assertIn(("Lowned/Guest;", "call", "()V"), value["declared"])
        self.assertNotIn(("Ljava/lang/Object;", "<init>", "()V"), value["declared"])
        self.assertEqual(value["parents"]["Lowned/Guest;"], ["Ljava/lang/Object;"])
        missing = unmatched_references(value, {"methods": [], "parents": {}})
        self.assertEqual(missing, [("Ljava/lang/Object;", "<init>", "()V")])

    def test_truncated_tables_bad_indices_and_uleb_overflow_are_rejected(self):
        data = bytearray(owned_dex())
        struct.pack_into("<I", data, 60, len(data) - 1)
        with self.assertRaises(DexError):
            Dex(data)
        data = bytearray(owned_dex())
        strings_offset = struct.unpack_from("<I", data, 68)[0]
        struct.pack_into("<I", data, strings_offset, 9999)
        with self.assertRaises(DexError):
            Dex(data).inventory()
        with self.assertRaises(DexError):
            Dex(owned_dex()).uleb(len(owned_dex()))
        dex = Dex(owned_dex())
        dex.data = b"\xff" * 5
        with self.assertRaises(DexError):
            dex.uleb(0)

    def test_inherited_methods_resolve_but_constructors_are_not_inherited(self):
        inventory = {"references": {("Lowned/Child;", "get", "()I"),
                                    ("Lowned/Child;", "<init>", "(I)V")},
                     "declared": set(), "native": set(),
                     "parents": {"Lowned/Child;": ["Ljava/util/Parent;"]}}
        capabilities = {"methods": [["Ljava/util/Parent;", "get", "()I"],
                                     ["Ljava/util/Parent;", "<init>", "(I)V"]],
                        "parents": {}}
        self.assertEqual(unmatched_references(inventory, capabilities),
                         [("Lowned/Child;", "<init>", "(I)V")])

    @unittest.skipUnless(os.environ.get("MANGA_TEST_APK_DIR"), "Pinned APK directory required")
    def test_actual_pinned_hentainexus_references_the_slice_api(self):
        root = Path(os.environ["MANGA_TEST_APK_DIR"])
        value = apk_inventory((root / "tachiyomi-en.hentainexus-v1.6.20.apk").read_bytes())
        self.assertIn(("Lkotlin/collections/ArraysKt;", "slice",
                       "([BLkotlin/ranges/IntRange;)Ljava/util/List;"), value["references"])


class EvidenceTests(unittest.TestCase):
    def test_report_cells_escape_identifiers_and_table_delimiters(self):
        self.assertEqual(cell('<init>|owned\n'), '&lt;init&gt;\\|owned ')

    def test_only_passing_tests_at_exact_checksum_and_source_index_count(self):
        entry = {"package": "owned", "sha256": "a" * 64}
        fixture = {**entry, "name": "owned.apk", "cases": [
            {"test": "suite::catalog", "sources": [17], "stages": ["popular"]},
            {"test": "suite::reader", "sources": [17], "stages": ["pages", "images"]},
        ]}
        passed = passing_tests("test suite::catalog ... ok\ntest suite::reader ... FAILED\n")
        result = fixture_evidence(entry, [fixture], passed)
        self.assertEqual(result["sources"]["17"]["stages"], ["popular"])
        self.assertFalse(result["sources"]["17"]["completeOwnedFlow"])
        self.assertFalse(result["liveVerified"])
        changed = fixture_evidence({**entry, "sha256": "b" * 64}, [fixture], passed)
        self.assertEqual(changed["sources"], {})
        self.assertEqual(changed["historical"][0]["name"], "owned.apk")

    def test_method_gap_ranking_counts_packages_once_across_source_languages(self):
        ref = ["Ljava/util/Owned;", "read", "()V"]
        row = {"package": "owned", "_unmatched": [ref], "probe": {"operations": [
            {"missingMethod": ref, "op": "popular", "source": 0},
            {"missingMethod": ref, "op": "popular", "source": 1},
        ]}}
        observed, potential = group_gaps([row])
        self.assertEqual(observed[0]["packageCount"], 1)
        self.assertEqual(observed[0]["sourceInstances"], 2)
        self.assertEqual(potential[0]["packageCount"], 1)

    def test_error_classification_keeps_secrets_and_fixture_failures_out_of_api_data(self):
        result = classify({"ok": False, "error": "uncaught exception: https://private.example/?token=secret"}, 1, 0)
        self.assertEqual(result["status"], "unclassifiedFailure")
        self.assertNotIn("secret", json.dumps(result))
        result = classify({"ok": False, "error": "resolution error: no method read ()V found (on Ljava/util/Owned; starting from Ljava/lang/Object;)"},
                          0, 0)
        self.assertEqual(result["missingMethod"], ["Ljava/util/Owned;", "read", "()V"])
        self.assertEqual(result["status"], "runtimeAPIError")
        self.assertEqual(classify({"ok": False, "error": "empty result"}, 1, 1)["status"],
                         "browserHarnessRequired")

    def test_catalog_parser_rejects_truncation_and_download_origins(self):
        with self.assertRaises(ValueError):
            catalog.protobuf(b"\x0a\x05x")
        for url in ["http://github.com/owned", "https://github.com@private.example/x",
                    "https://private.example/x", "https://github.com:444/x"]:
            with self.assertRaises(ValueError):
                catalog.validate_url(url)

    def test_apk_digests_use_exact_uploaded_assets_and_one_lookup_per_release(self):
        base = "https://github.com/keiyoushi/extensions/releases/download/frozen/"
        names = ["tachiyomi-" + suffix + ".apk" for suffix in ("valid", "duplicate", "missing")]
        payload = {"tag_name": "frozen", "draft": False, "assets": [
            {"name": name, "browser_download_url": base + name,
             "state": "uploaded", "digest": "sha256:" + "A" * 64}
            for name in (names[0], names[1], names[1])
        ] + [{"name": names[2], "browser_download_url": base + names[2],
              "state": "new", "digest": "sha256:" + "B" * 64}]}
        entries = [{"url": base + name} for name in names]
        with patch.object(catalog, "fetch", return_value=json.dumps(payload).encode()) as fetch:
            fingerprint = catalog.resolve_apk_digests(entries)
            fetch.assert_called_once_with(
                "https://api.github.com/repos/keiyoushi/extensions/releases/tags/frozen",
                8 * 1024 * 1024)
        self.assertEqual([e["sha256"] for e in entries], ["a" * 64, "", ""])
        self.assertRegex(fingerprint, r"^[a-f0-9]{64}$")

    def test_release_lookup_failure_and_wrong_digest_cannot_supply_apk_bytes(self):
        url = "https://github.com/keiyoushi/extensions/releases/download/frozen/tachiyomi-test.apk"
        entry = {"url": url}
        with patch.object(catalog, "fetch", side_effect=OSError) as fetch, \
                patch.object(catalog, "RELEASE_RETRY_DELAYS", (0, 0)), tempfile.TemporaryDirectory() as tmp:
            catalog.resolve_apk_digests([entry])
            self.assertEqual(fetch.call_count, 3)
            with self.assertRaisesRegex(ValueError, "checksum unavailable"):
                catalog.verified_apk(entry, Path(tmp))
        with patch.object(catalog, "fetch", return_value=b"wrong APK"), tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                catalog.verified_apk({**entry, "sha256": "a" * 64}, Path(tmp))
            self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_release_lookups_are_reused_from_the_cache_and_failures_name_the_status(self):
        import urllib.error
        url = "https://github.com/keiyoushi/extensions/releases/download/frozen/tachiyomi-test.apk"
        release = {"tag_name": "frozen", "draft": False, "assets": [
            {"state": "uploaded", "name": "tachiyomi-test.apk", "browser_download_url": url, "digest": "sha256:" + "a" * 64}]}
        with tempfile.TemporaryDirectory() as tmp, \
                patch.object(catalog, "fetch", return_value=json.dumps(release).encode()) as fetch:
            first = [{"url": url}]
            catalog.resolve_apk_digests(first, Path(tmp))
            again = [{"url": url}]
            catalog.resolve_apk_digests(again, Path(tmp))
            self.assertEqual(fetch.call_count, 1)
            self.assertEqual(first, again)
            self.assertEqual(again[0]["sha256"], "a" * 64)
        limited = urllib.error.HTTPError("https://api.github.com", 403, "rate limited", {}, None)
        with tempfile.TemporaryDirectory() as tmp, patch.object(catalog, "fetch", side_effect=limited), \
                patch.object(catalog, "RELEASE_RETRY_DELAYS", (0, 0)), patch("sys.stderr") as err:
            entry = {"url": url}
            catalog.resolve_apk_digests([entry], Path(tmp))
            self.assertEqual(entry["sha256"], "")
            self.assertIn("HTTPError 403", "".join(c.args[0] for c in err.write.call_args_list))
            self.assertFalse((Path(tmp) / "releases").exists(), "Failed lookups are not cached")

    def test_latest_catalog_resolves_to_one_pinned_commit(self):
        sha = "84bc090b9e55ab397dcf865ceb068be6df409e5f"
        with patch.object(catalog, "fetch", return_value=json.dumps({"sha": sha}).encode()) as fetch:
            self.assertEqual(catalog.latest_ref(), sha)
            fetch.assert_called_once_with("https://api.github.com/repos/keiyoushi/extensions/commits/repo", 2 * 1024 * 1024)
        for bad in ({"sha": "repo"}, {"sha": None}, {}):
            with patch.object(catalog, "fetch", return_value=json.dumps(bad).encode()):
                with self.assertRaisesRegex(ValueError, "catalog commit"):
                    catalog.latest_ref()

    def test_verified_apk_is_cached_by_its_exact_digest(self):
        body = b"owned APK fixture"
        url = "https://github.com/keiyoushi/extensions/releases/download/frozen/tachiyomi-test.apk"
        digest = hashlib.sha256(body).hexdigest()
        entry = {"url": url, "sha256": digest}
        with patch.object(catalog, "fetch", return_value=body) as fetch, tempfile.TemporaryDirectory() as tmp:
            path, data = catalog.verified_apk(entry, Path(tmp))
            self.assertEqual((path.name, data), (digest + ".apk", body))
            self.assertEqual(catalog.verified_apk(entry, Path(tmp)), (path, body))
            fetch.assert_called_once_with(url, catalog.MAX_APK)

    def test_fixture_inventory_checksums_match_the_actual_test_downloader(self):
        import re
        fixtures = json.loads((ROOT / "Tools/MangaRuntime/support/compatibility-fixtures.json").read_text())
        script = (ROOT / "scripts/test-manga-runtime.sh").read_text()
        expected = dict(re.findall(r"'([^']+\.apk)': '([0-9a-f]{64})'", script))
        self.assertEqual({f["name"]: f["sha256"] for f in fixtures["fixtures"]}, expected)
        allowed = {"inspect", "settings", "popular", "latest", "search", "details", "chapters", "pages", "images"}
        for fixture in fixtures["fixtures"]:
            for case in fixture["cases"]:
                self.assertLessEqual(set(case["stages"]), allowed, fixture["name"])


class MatrixTests(unittest.TestCase):
    def entry(self, **changes):
        value = {"package": "eu.kanade.tachiyomi.extension.en.owned", "name": "owned-v1.apk", "sha256": "a" * 64,
                 "displayName": "Owned extension", "evidence": {"sources": {}, "historical": []},
                 "declaredSources": [{"id": "42", "name": "Owned source", "language": "en"}],
                 "probe": {"sources": [0], "sourceMetadata": [{"index": 0, "id": "42", "language": "en"}],
                           "operations": [], "processStatus": "completed"}}
        value.update(changes)
        return value

    def matrix(self, *entries):
        return make_matrix({"packages": list(entries), "catalogRef": "b" * 40, "runtimeRevision": "c" * 40,
                            "summary": {"catalogPackages": len(entries)}, "observedGaps": []})

    def test_only_complete_exact_source_fixtures_verify_reading(self):
        value = self.entry()
        value["probe"]["operations"] = [{"op": op, "source": 0, "status": "ownedResponseAccepted"} for op in ("popular", "book", "pages", "image")]
        self.assertEqual(self.matrix(value)["rows"][0]["status"], "unverified")
        self.assertEqual(self.matrix(value)["rows"][0]["stages"]["pages"], "probeOnly")
        value["evidence"]["sources"]["0"] = {"stages": ["popular", "details", "chapters", "pages"], "tests": ["owned::partial"]}
        self.assertEqual(self.matrix(value)["rows"][0]["status"], "partial")
        value["evidence"]["sources"]["0"]["stages"].append("images")
        self.assertEqual(self.matrix(value)["rows"][0]["status"], "verified")
        value["probe"]["sources"].append(1)
        self.assertEqual({r["sourceIndex"]: r["status"] for r in self.matrix(value)["rows"]},
                         {0: "verified", 1: "unverified"})
        value["evidence"] = {"sources": {}, "historical": [{"name": "old.apk"}]}
        self.assertTrue(all(r["status"] == "unverified" for r in self.matrix(value)["rows"]))

    def test_reading_blockers_are_distinct_from_settings_errors_and_unknown_failures(self):
        value = self.entry()
        value["probe"]["operations"] = [{"source": 0, "op": "settings", "status": "runtimeAPIError", "missingClass": "Landroid/Owned;"},
                                          {"source": 0, "op": "pages", "status": "unclassifiedFailure"}]
        self.assertEqual(self.matrix(value)["rows"][0]["status"], "unverified")
        value["probe"]["operations"].append({"source": 0, "op": "pages", "status": "runtimeAPIError", "missingClass": "Lokhttp3/Owned;"})
        self.assertEqual(self.matrix(value)["rows"][0]["status"], "unsupported")
        value["probe"] = {"sources": [], "operations": [{"source": None, "op": "inspect", "status": "runtimeAPIError", "missingClass": "LOwned;"}], "processStatus": "completed"}
        row = self.matrix(value)["rows"][0]
        self.assertIsNone(row["sourceIndex"])
        self.assertEqual(set(row["stages"].values()), {"blocked"})

    def test_identity_joins_catalog_by_id_without_assuming_language_order(self):
        value = self.entry()
        value["declaredSources"].append({"id": "17", "name": "Owned French", "language": "fr"})
        value["probe"].update(sources=[0, 1], sourceMetadata=[{"index": 0, "id": "17", "language": "fr"}, {"index": 1, "id": "42", "language": "en"}])
        rows = {r["sourceIndex"]: r for r in self.matrix(value)["rows"]}
        self.assertEqual((rows[0]["name"], rows[0]["language"]), ("Owned French", "fr"))
        self.assertEqual(rows[1]["name"], "Owned source")
        value["probe"].pop("sourceMetadata")
        rows = self.matrix(value)["rows"]
        self.assertTrue(all(r["language"] == "" for r in rows if r["sourceIndex"] is not None))
        self.assertEqual({r["sourceID"] for r in rows if r["sourceIndex"] is None}, {"17", "42"})

    def test_unloaded_catalog_sources_are_tracked_by_id_without_inventing_indices(self):
        value = self.entry()
        value["declaredSources"].append({"id": "17", "name": "Owned French", "language": "fr"})
        matrix = self.matrix(value)
        by_id = {row["sourceID"]: row for row in matrix["rows"]}
        self.assertEqual(by_id["42"]["sourceIndex"], 0)
        self.assertIsNone(by_id["17"]["sourceIndex"])
        self.assertEqual(by_id["17"]["language"], "fr")
        self.assertTrue(by_id["17"]["incomplete"])
        self.assertEqual(matrix["notEnumeratedSources"], 1)
        self.assertEqual(matrix["packageOnlyRows"], 0)

    def test_library_ranking_counts_packages_once_and_excludes_guest_declarations(self):
        supplied = ("Lkotlin/Owned;", "call", "()V")
        families = dependency_families({"references": {supplied, ("Lokhttp3/Request;", "build", "()V"), ("Lokhttp3/Headers;", "get", "()V")}, "declared": {supplied}})
        self.assertEqual(families, {"OkHttp": {"classes": 2, "methods": 2}})
        value = self.entry(dependencyFamilies=families)
        gaps = [{"api": "Lokhttp3/Headers; get ()V", "packages": [value["package"]]}]
        summary = dependency_summary([value], gaps)
        self.assertEqual((summary[0]["referencingPackages"], summary[0]["blockedPackages"]), (1, 1))

    def test_html_metadata_and_spreadsheet_formulas_remain_inert(self):
        value = self.entry(displayName='</script><img src=x onerror=alert(1)>')
        value["declaredSources"][0]["name"] = '=HYPERLINK("https://example.invalid")'
        matrix = self.matrix(value)
        html = render_html(matrix)
        self.assertNotIn('</script><img', html)
        self.assertIn('\\u003c/script\\u003e', html)
        import csv, io
        rows = list(csv.reader(io.StringIO(render_csv(matrix))))
        self.assertTrue(rows[1][0].startswith("'="))
        self.assertIn("textContent", html)
        self.assertNotIn("innerHTML", html)

    def test_probe_metadata_keeps_only_bounded_ids_and_languages(self):
        from manga_audit.runtime import probe
        secret = "private-token-must-not-escape"
        class FakeRuntime:
            def __init__(self, _path): pass
            def execute(self, _apk, _command):
                return {"ok": True, "data": {"sources": [
                    {"index": 0, "id": "42", "language": "en", "name": secret, "homeURL": "https://private.example/" + secret},
                    {"index": 1, "id": secret, "language": "fr"}]}}, 0, 0
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory); (root / "owned.apk").write_bytes(b"owned")
            with patch("manga_audit.runtime.OfflineRuntime", FakeRuntime):
                probe("unused", root / "owned.apk", root / "probe.jsonl", True, seconds=0)
            text = (root / "probe.jsonl").read_text()
            self.assertNotIn(secret, text)
            self.assertEqual(cli.read_probe(root / "probe.jsonl")["sourceMetadata"], [{"index": 0, "id": "42", "language": "en"}])

    def test_filter_lists_run_after_every_reading_probe_and_never_count_as_reading_cells(self):
        from manga_audit.runtime import probe
        commands = []
        class FakeRuntime:
            def __init__(self, _path): pass
            def execute(self, _apk, command):
                commands.append(command)
                if command["op"] == "inspect":
                    return {"ok": True, "data": {"sources": [{"index": 0, "id": "42", "language": "en"},
                                                             {"index": 1, "id": "43", "language": "fr"}]}}, 0, 0
                if command["op"] == "filters":
                    return {"ok": True, "data": {"filters": [
                        {"type": "header", "name": "Owned"}, {"type": "unsupported", "name": "Range"},
                        {"type": "group", "name": "Genres", "filters": [{"type": "unsupported", "name": "Slider"}]}]}}, 0, 0
                return {"ok": True, "data": {"mangas": []}}, 0, 0
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory); (root / "owned.apk").write_bytes(b"owned")
            with patch("manga_audit.runtime.OfflineRuntime", FakeRuntime):
                probe("unused", root / "owned.apk", root / "probe.jsonl", True, seconds=30)
            ops = [command["op"] for command in commands]
            self.assertEqual(ops[-2:], ["filters", "filters"], "Filter lists come after every source's reading probes")
            self.assertTrue(all(command.get("cacheDirectory") for command in commands if command["op"] == "filters"))
            result = cli.read_probe(root / "probe.jsonl")
            filters = [op for op in result["operations"] if op["op"] == "filters"]
            self.assertEqual([op["unsupportedFilters"] for op in filters], [2, 2])
        from manga_audit.report import filter_summary
        self.assertEqual(filter_summary([{"probe": result}]),
                         {"probed": 2, "listed": 2, "withUnsupportedKinds": 2, "runtimeAPIErrors": 0})
        # A filter probe never stands in for a reading probe that did not run.
        result["operations"] = [op for op in result["operations"] if op["op"] != "image"]
        with patch.object(cli, "read_probe", return_value=result), patch("subprocess.run") as run:
            run.return_value.returncode = 0
            counted = cli.run_probe("unused", root / "owned.apk", True, 5, Path(tempfile.gettempdir()))
        self.assertEqual(counted["expectedOperationCells"], 14)
        self.assertEqual(counted["unexecutedOperationCells"], 2)


if __name__ == "__main__":
    unittest.main()
