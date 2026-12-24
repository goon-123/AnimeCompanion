"""Keiyoushi's gzip/protobuf catalog and downloadable APK verification."""
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time
import urllib.parse
import urllib.request

from .dex import MAX_APK


ALLOWED_HOSTS = {"api.github.com", "github.com", "raw.githubusercontent.com",
                 "release-assets.githubusercontent.com", "objects.githubusercontent.com"}
APK_PATH = re.compile(r"/keiyoushi/extensions/releases/download/([A-Za-z0-9_-]+)/(tachiyomi-[A-Za-z0-9_.-]+\.apk)")


class HTTPSRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        validate_url(newurl)
        redirected = super().redirect_request(request, fp, code, message, headers, newurl)
        if redirected is not None and urllib.parse.urlsplit(newurl).hostname != "api.github.com":
            redirected.remove_header("Authorization")
        return redirected


def validate_url(url):
    parts = urllib.parse.urlsplit(url)
    if (parts.scheme != "https" or parts.hostname not in ALLOWED_HOSTS
            or parts.username or parts.password or parts.port not in (None, 443)):
        raise ValueError("Audit download must use an approved HTTPS host")


def fetch(url, limit):
    validate_url(url)
    opener = urllib.request.build_opener(HTTPSRedirect())
    request = urllib.request.Request(url)
    if urllib.parse.urlsplit(url).hostname == "api.github.com":
        request.add_header("Accept", "application/vnd.github+json")
        # CI passes its read-only job token; anonymous calls share a small
        # per-IP rate limit. Only api.github.com receives it, never redirects.
        token = os.environ.get("GITHUB_TOKEN", "")
        if re.fullmatch(r"[A-Za-z0-9_]{20,255}", token):
            request.add_header("Authorization", "Bearer " + token)
    with opener.open(request, timeout=30) as response:
        data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("Audit download exceeds limit")
    return data


def protobuf(data):
    pos = 0

    def varint():
        nonlocal pos
        result = 0
        for shift in range(0, 70, 7):
            if pos >= len(data):
                raise ValueError("Truncated protobuf")
            value = data[pos]
            pos += 1
            result |= (value & 127) << shift
            if not value & 128:
                return result
        raise ValueError("Invalid protobuf integer")

    fields = {}
    while pos < len(data):
        key = varint()
        if key >> 3 == 0:
            raise ValueError("Invalid protobuf field")
        if key & 7 == 0:
            value = varint()
        elif key & 7 == 2:
            size = varint()
            if size > len(data) - pos:
                raise ValueError("Truncated protobuf field")
            value = data[pos:pos + size]
            pos += size
        else:
            raise ValueError("Unsupported protobuf wire type")
        fields.setdefault(key >> 3, []).append(value)
    return fields


def latest_ref():
    """The commit Keiyoushi's published catalog (the `repo` branch) is at now.

    A run that follows the latest catalog still pins this one commit, so its
    report names exactly what it audited.
    """
    url = "https://api.github.com/repos/keiyoushi/extensions/commits/repo"
    sha = json.loads(fetch(url, 2 * 1024 * 1024)).get("sha", "")
    if not isinstance(sha, str) or not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise ValueError("Unexpected catalog commit metadata")
    return sha


def catalog(ref, *, allow_moving_ref=False):
    if not re.fullmatch(r"[0-9a-f]{40}", ref) and not (allow_moving_ref and ref == "repo"):
        raise ValueError("Catalog revision must be a full commit SHA")
    base = f"https://raw.githubusercontent.com/keiyoushi/extensions/{ref}"
    raw = fetch(base + "/index.pb", 4 * 1024 * 1024)
    if raw[:2] == b"\x1f\x8b":
        with gzip.GzipFile(fileobj=io.BytesIO(raw)) as stream:
            expanded = stream.read(8 * 1024 * 1024 + 1)
    else:
        expanded = raw
    if len(expanded) > 8 * 1024 * 1024:
        raise ValueError("Expanded catalog exceeds limit")
    index = protobuf(protobuf(expanded)[101][0])[1]
    entries = []
    for encoded in index:
        entry = protobuf(encoded)
        package = entry[2][0].decode()
        resources = protobuf(entry[3][0])
        url = resources[1][0].decode()
        if not re.fullmatch(r"eu\.kanade\.tachiyomi\.extension\.[A-Za-z0-9_.]+", package):
            raise ValueError("Invalid catalog identifiers")
        _, name = apk_location(url)
        public_sources = []
        for encoded_source in entry.get(8, []):
            source = protobuf(encoded_source)
            source_id = source[1][0]
            if source_id >= 1 << 63:
                source_id -= 1 << 64
            source_name, language = source[2][0].decode(), source[3][0].decode()
            if len(source_name) > 240 or not re.fullmatch(r"[A-Za-z0-9-]{1,12}", language):
                raise ValueError("Invalid public source metadata")
            # Names come from the public frozen catalog, never guest responses;
            # home URLs and arbitrary guest display strings stay out of reports.
            public_sources.append({"id": str(source_id), "name": source_name, "language": language})
        display_name = entry[1][0].decode()
        if len(display_name) > 240 or len(public_sources) > 512:
            raise ValueError("Catalog display metadata exceeds limit")
        entries.append({"package": package, "name": name,
                        "url": url, "api": entry[4][0].decode(),
                        "displayName": display_name, "version": entry[6][0].decode(),
                        # Keiyoushi's content rating: 3 marks an adult-only extension.
                        "adult": entry.get(7) == [3],
                        "declaredSources": public_sources})
    if len({entry["package"] for entry in entries}) != len(entries):
        raise ValueError("Duplicate catalog package")
    return entries, {"indexSHA256": hashlib.sha256(raw).hexdigest()}


def apk_location(url):
    parts = urllib.parse.urlsplit(url)
    match = APK_PATH.fullmatch(parts.path)
    if parts.scheme != "https" or parts.netloc != "github.com" or parts.query or parts.fragment or not match:
        raise ValueError("Unexpected catalog APK origin or path")
    return match.groups()


def release_assets(tag):
    url = f"https://api.github.com/repos/keiyoushi/extensions/releases/tags/{tag}"
    release = json.loads(fetch(url, 8 * 1024 * 1024))
    if release["tag_name"] != tag or release["draft"] is not False:
        raise ValueError("Unexpected release metadata")
    assets = {}
    for asset in release["assets"]:
        if asset["state"] == "uploaded":
            key = (asset["name"], asset["browser_download_url"])
            # Ambiguous entries cannot supply an authoritative digest.
            assets[key] = asset.get("digest") if key not in assets else None
    return assets


# Pauses before retrying a release lookup that failed on the network. One
# transient API error otherwise leaves every APK of that release unchecked.
RELEASE_RETRY_DELAYS = (2.0, 6.0)


def release_assets_with_retry(tag):
    for delay in (*RELEASE_RETRY_DELAYS, None):
        try:
            return release_assets(tag)
        except OSError:
            if delay is None:
                raise
            time.sleep(delay)
    raise OSError("unreachable")


def cached_release_assets(tag, cache):
    """A release's asset digests, kept in the APK cache between runs.

    Keiyoushi publishes a new tag for each build, so a tag's assets do not
    change; a full audit otherwise spends one API call per release (about
    650) and two audits within an hour exhaust the job token's rate limit.
    A digest that did change still cannot supply bytes: the download is
    checked against it and fails. Only complete lookups are kept.
    """
    path = cache / "releases" / (tag + ".json") if cache else None
    if path is not None and path.is_file():
        try:
            stored = json.loads(path.read_text())
            return {(name, url): digest for name, url, digest in stored}
        except (OSError, ValueError, TypeError):
            pass
    assets = release_assets_with_retry(tag)
    if path is not None and assets and all(isinstance(d, str) for d in assets.values()):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(sorted([name, url, digest] for (name, url), digest in assets.items())))
    return assets


def lookup_error(error):
    status = getattr(error, "code", None)
    return f"{type(error).__name__} {status}" if isinstance(status, int) else type(error).__name__


def resolve_apk_digests(entries, cache=None):
    """Query each release once and hash the exact URL/digest pairs used by the audit."""
    releases = {}
    digests = {}
    for entry in entries:
        url = entry["url"]
        tag, name = apk_location(url)
        if tag not in releases:
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", tag):
                raise ValueError("Unexpected release tag")
            try:
                releases[tag] = cached_release_assets(tag, cache)
            except (OSError, ValueError, KeyError, TypeError) as error:
                print(json.dumps({"releaseLookupFailed": tag, "error": lookup_error(error)}), file=sys.stderr, flush=True)
                releases[tag] = {}
        digest = releases[tag].get((name, url))
        match = re.fullmatch(r"sha256:([a-fA-F0-9]{64})", digest) if isinstance(digest, str) else None
        entry["sha256"] = match[1].lower() if match else ""
        digests[url] = entry["sha256"]
    return hashlib.sha256(json.dumps(digests, sort_keys=True).encode()).hexdigest()


def verified_apk(entry, cache):
    if not re.fullmatch(r"[a-f0-9]{64}", entry["sha256"]):
        raise ValueError("Published APK checksum unavailable")
    path = cache / (entry["sha256"] + ".apk")
    if path.exists():
        data = path.read_bytes()
    else:
        data = fetch(entry["url"], MAX_APK)
    if hashlib.sha256(data).hexdigest() != entry["sha256"]:
        raise ValueError("APK checksum mismatch")
    if not path.exists():
        # Cache names are validated content digests, never repository paths.
        with tempfile.NamedTemporaryFile(dir=cache, delete=False) as stream:
            stream.write(data)
            temporary = Path(stream.name)
        temporary.replace(path)
    return path, data
