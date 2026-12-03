#!/usr/bin/env python3
"""Exercise published, hash-verified APKs against the actual on-device C ABI.

Development only. No APK or website content is bundled in the application.
By default the host returns an empty owned HTML document: this separates
missing runtime APIs from unavailable websites. --live makes public catalog
requests (never chapter/image downloads) and keeps cookies within one source.
"""
import argparse
import base64
import ctypes
import json
from pathlib import Path
import sys
import urllib.error
import urllib.request
import http.cookiejar

from manga_audit.catalog import catalog, resolve_apk_digests, verified_apk


class Runtime:
    def __init__(self, library):
        self.lib = ctypes.CDLL(str(library.resolve()))
        self.libc = ctypes.CDLL(None)
        self.libc.strdup.argtypes = [ctypes.c_char_p]
        self.libc.strdup.restype = ctypes.c_void_p
        self.libc.free.argtypes = [ctypes.c_void_p]
        self.callback_type = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_char_p)
        self.release_type = ctypes.CFUNCTYPE(None, ctypes.c_void_p)
        self.lib.ac_manga_execute.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_char_p,
                                             self.callback_type, self.release_type, ctypes.c_void_p]
        self.lib.ac_manga_execute.restype = ctypes.c_void_p
        self.lib.ac_manga_free_string.argtypes = [ctypes.c_void_p]

    def execute(self, apk, command, live=False, owned_response=None):
        requests = []
        opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))

        def host(_context, request):
            request = json.loads(request)
            item = {"url": request["url"], "method": request["method"]}
            requests.append(item)
            status, headers, body = 200, [["Content-Type", "text/html"]], b"<html><body></body></html>"
            if owned_response is not None:
                body = owned_response
            if live:
                try:
                    outbound = urllib.request.Request(request["url"],
                        data=request.get("body", "").encode() if request.get("body") is not None else None,
                        headers=dict(request["headers"]), method=request["method"])
                    try:
                        response = opener.open(outbound, timeout=20)
                    except urllib.error.HTTPError as error:
                        response = error
                    with response:
                        status, headers, body = response.code, list(response.headers.items()), response.read(16_000_001)
                    if len(body) > 16_000_000:
                        raise ValueError("Oversized response")
                except Exception as error:
                    item["networkError"] = str(error)
                    status, headers, body = 599, [], b""
            item["status"] = status
            payload = json.dumps({"code": status, "headers": headers,
                                  "bodyBase64": base64.b64encode(body).decode()}).encode()
            return self.libc.strdup(payload)

        callback = self.callback_type(host)
        release = self.release_type(self.libc.free)
        buffer = ctypes.create_string_buffer(apk)
        result = self.lib.ac_manga_execute(buffer, len(apk), json.dumps(command).encode(), callback, release, None)
        try:
            return {**json.loads(ctypes.string_at(result)), "requests": requests}
        finally:
            self.lib.ac_manga_free_string(result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=Path("Tools/MangaRuntime/target/debug/deps/libanime_manga_runtime.so"))
    parser.add_argument("--cache", type=Path, default=Path("Tools/MangaRuntime/target/audit-apks"))
    parser.add_argument("--live", action="store_true")
    parser.add_argument("--owned-response", type=Path, help="Owned HTML/JSON response for every catalog request")
    parser.add_argument("--packages", nargs="+", default=[
        "all.mangadex", "all.mangafire", "en.asurascans", "en.comix", "en.manhuaus",
        "en.mangabuddy", "en.mangabat", "en.mangakakalot", "en.mangakatana",
        "en.mangahere", "en.mangafreak", "all.webtoons", "en.weebcentral"])
    args = parser.parse_args()
    runtime = Runtime(args.library)
    args.cache.mkdir(parents=True, exist_ok=True)
    entries, _ = catalog("repo", allow_moving_ref=True)
    by_suffix = {e["package"].split(".extension.", 1)[1]: e for e in entries}
    selected = {name: by_suffix[name] for name in args.packages if name in by_suffix}
    resolve_apk_digests(selected.values())
    missing_digest = False
    for name in args.packages:
        entry = selected.get(name)
        if entry is None:
            print(json.dumps({"package": name, "error": "Not in current catalog"}), flush=True)
            continue
        if not entry["sha256"]:
            print(json.dumps({"package": name, "error": "Published APK checksum unavailable"}), flush=True)
            missing_digest = True
            continue
        _, apk = verified_apk(entry, args.cache)
        inspected = runtime.execute(apk, {"op": "inspect"})
        sources = inspected.get("data", {}).get("sources", [])
        source = next((s for s in sources if s["language"] == "en"), sources[0] if sources else None)
        if source is None:
            output = {"package": name, "version": entry["name"], "inspection": inspected}
        else:
            command = {"op": "popular", "source": source["index"], "modern": entry["api"] == "1.6"}
            output = {"package": name, "version": entry["name"], "source": source,
                      "catalog": runtime.execute(apk, command, args.live,
                          args.owned_response.read_bytes() if args.owned_response else None)}
            if output["catalog"].get("ok"):
                mangas = output["catalog"].pop("data", {}).get("mangas", [])
                output["catalog"]["entries"] = len(mangas)
        print(json.dumps(output), flush=True)
    return 2 if missing_digest else 0


if __name__ == "__main__":
    raise SystemExit(main())
