#!/usr/bin/env python3
"""Build small, synthetic Tachimanga backups for AnimeCore's import tests.

Nothing here comes from a real person's library. The .tmb copies the layout
Tachimanga writes (a zip with zip64 size fields and data descriptors holding
meta.json and contents.zip, which holds tachimanga.db). Its Setting and
SyncState tables hold fake values so the tests can show the importer never
reads them.

    python3 -I scripts/make-tachimanga-fixtures.py Tests/AnimeCoreTests/Fixtures
"""
import gzip
import io
import json
import os
import sqlite3
import struct
import sys
import tempfile
import zipfile
import zlib

FAKE_SECRET = "FAKE-TACHIMANGA-TOKEN-never-read"
DAY = 86_400
BASE = 1_780_000_000  # 2026-05-28, seconds

SOURCES = [  # id, name, language
    (1001, "Alpha Scans", "en"),
    (2002, "Beta Comics", "es"),
    (-3003, "Gamma Archive", "en"),
]
CATEGORIES = [  # id, name, order, deleted
    (1, "Reading", 1, 0),
    (2, "Completed", 2, 0),
    (3, "Old shelf", 3, 1),
    (4, "Late night", 4, 0),
]
# id, source, url, title, in_library, categories, chapters
# chapter: url, name, read, bookmark, last_page_read, page_count, last_read_at, number
SERIES = [
    (1, 1001, "/series/solo-hero", "Solo Hero", 1, [1], [
        ("/series/solo-hero/1", "Chapter 1", 1, 0, 0, 18, BASE + DAY, 1.0),
        ("/series/solo-hero/2", "Chapter 2", 0, 0, 4, 20, BASE + 2 * DAY, 2.0),
        ("/series/solo-hero/3", "Chapter 3", 0, 1, 0, 0, 0, 3.0),
        ("/series/solo-hero/4", "Chapter 4", 0, 0, 0, 0, 0, 4.0),
    ]),
    (2, 1001, "/series/quiet-garden", "Quiet Garden", 1, [2, 4], [
        ("/series/quiet-garden/1", "Episode 1", 1, 0, 11, 12, BASE + 3 * DAY, 1.0),
    ]),
    (3, 2002, "/b/night-market", "Night Market", 1, [1], [
        ("/b/night-market/1", "Capítulo 1", 1, 0, 0, 0, BASE + 4 * DAY, 1.0),
    ]),
    (4, -3003, "/g/lost-signal", "Lost Signal", 1, [], [
        ("/g/lost-signal/1", "Part 1", 1, 0, 0, 0, BASE + 5 * DAY, 1.0),
    ]),
    (5, 1001, "/series/old-story", "Old Story", 0, [], [
        ("/series/old-story/7", "Chapter 7", 0, 0, 2, 9, BASE + 6 * DAY, 7.0),
    ]),
]
HISTORY = {1: "/series/solo-hero/2", 5: "/series/old-story/7"}
TRACKS = [  # manga, sync_id, remote_id, title, url
    (1, 11, 555, "Solo Hero", "https://mangabaka.org/555"),
    (2, 2, 777, "Quiet Garden", "https://anilist.co/manga/777"),
]


def chapter_row(series_id, chapter):
    return next(c for s in SERIES if s[0] == series_id for c in s[6] if c[0] == chapter)


# --- .tmb -----------------------------------------------------------------

def database_bytes():
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "tachimanga.db")
        db = sqlite3.connect(path)
        db.executescript("""
            CREATE TABLE Source (id BIGINT PRIMARY KEY, name TEXT, lang TEXT, extension INTEGER, is_nsfw INTEGER);
            CREATE TABLE Manga (id INTEGER PRIMARY KEY, url TEXT, title TEXT, initialized INTEGER, artist TEXT, author TEXT,
                description TEXT, genre TEXT, status INTEGER, thumbnail_url TEXT, in_library INTEGER, in_library_at INTEGER,
                source BIGINT, real_url TEXT, memo TEXT);
            CREATE TABLE Chapter (id INTEGER PRIMARY KEY, url TEXT, name TEXT, date_upload INTEGER, chapter_number REAL,
                scanlator TEXT, read INTEGER, bookmark INTEGER, last_page_read INTEGER, last_read_at INTEGER, fetched_at INTEGER,
                source_order INTEGER, page_count INTEGER, manga INTEGER, memo TEXT);
            CREATE TABLE Category (id INTEGER PRIMARY KEY, name TEXT, "order" INTEGER, is_default INTEGER, is_delete INTEGER);
            CREATE TABLE CategoryManga (id INTEGER PRIMARY KEY, category INTEGER, manga INTEGER);
            CREATE TABLE History (id INTEGER PRIMARY KEY, is_delete INTEGER, manga_id INTEGER, last_chapter_id INTEGER,
                last_read_at INTEGER, last_chapter_name TEXT, read_duration INTEGER);
            CREATE TABLE TrackRecord (id INTEGER PRIMARY KEY, manga_id INTEGER, sync_id INTEGER, remote_id BIGINT,
                title TEXT, last_chapter_read REAL, status INTEGER, remote_url TEXT, is_delete INTEGER);
            CREATE TABLE Setting (id INTEGER PRIMARY KEY, key TEXT, value TEXT);
            CREATE TABLE SyncState (id INTEGER PRIMARY KEY, token TEXT);
        """)
        db.executemany("INSERT INTO Source VALUES (?,?,?,0,0)", SOURCES)
        db.executemany('INSERT INTO Category (id,name,"order",is_default,is_delete) VALUES (?,?,?,0,?)', CATEGORIES)
        chapter_id = 0
        for sid, source, url, title, library, cats, chapters in SERIES:
            db.execute("INSERT INTO Manga VALUES (?,?,?,1,?,?,?,?,?,?,?,?,?,?,'{}')",
                       (sid, url, title, "Artist " + title, "Author " + title, "About " + title, "Action, Drama",
                        1, "https://img.example/" + str(sid) + ".jpg", library, BASE - sid * DAY if library else 0,
                        source, "https://example.invalid" + url))
            for category in cats:
                db.execute("INSERT INTO CategoryManga (category, manga) VALUES (?,?)", (category, sid))
            for order, (curl, name, read, mark, page, count, last, number) in enumerate(chapters):
                chapter_id += 1
                db.execute("INSERT INTO Chapter VALUES (?,?,?,?,?,?,?,?,?,?,0,?,?,?,'{}')",
                           (chapter_id, curl, name, (BASE - DAY) * 1000, number, "Team " + str(sid), read, mark, page,
                            last, len(chapters) - order, count, sid))
        for sid, curl in HISTORY.items():
            cid = db.execute("SELECT id FROM Chapter WHERE url = ?", (curl,)).fetchone()[0]
            db.execute("INSERT INTO History (is_delete, manga_id, last_chapter_id, last_read_at, last_chapter_name, read_duration)"
                       " VALUES (0,?,?,?,?,60)", (sid, cid, chapter_row(sid, curl)[6], chapter_row(sid, curl)[1]))
        db.execute("INSERT INTO History (is_delete, manga_id, last_chapter_id, last_read_at) VALUES (1, 2, 5, ?)", (BASE + 99 * DAY,))
        for manga, sync, remote, title, url in TRACKS:
            db.execute("INSERT INTO TrackRecord (manga_id, sync_id, remote_id, title, last_chapter_read, status, remote_url, is_delete)"
                       " VALUES (?,?,?,?,1,1,?,0)", (manga, sync, remote, title, url))
        db.execute("INSERT INTO Setting (key, value) VALUES ('UserCredentials', ?)",
                   (json.dumps({"email": "nobody@example.invalid", "token": FAKE_SECRET}),))
        db.execute("INSERT INTO SyncState (token) VALUES (?)", (FAKE_SECRET,))
        db.commit(); db.close()
        with open(path, "rb") as handle:
            return handle.read()


def tachimanga_zip(entries):
    """Write entries the way Tachimanga does: deflate, data descriptors,
    0xFFFFFFFF sizes with zip64 extra fields in both headers."""
    out = io.BytesIO(); central = []
    for name, data in entries:
        raw = name.encode()
        packer = zlib.compressobj(6, zlib.DEFLATED, -15)
        packed = packer.compress(data) + packer.flush()
        crc = zlib.crc32(data) & 0xFFFFFFFF
        offset = out.tell()
        local_extra = struct.pack("<HHQQ", 1, 16, 0, 0)
        out.write(struct.pack("<IHHHHHIIIHH", 0x04034B50, 45, 0x0808, 8, 0, 0x21, 0, 0xFFFFFFFF, 0xFFFFFFFF,
                              len(raw), len(local_extra)) + raw + local_extra)
        out.write(packed)
        out.write(struct.pack("<IIQQ", 0x08074B50, crc, len(packed), len(data)))
        central.append((raw, crc, len(packed), len(data), offset))
    start = out.tell()
    for raw, crc, packed, size, offset in central:
        extra = struct.pack("<HHQQ", 1, 16, size, packed)
        out.write(struct.pack("<IHHHHHHIIIHHHHHII", 0x02014B50, 0x0313, 45, 0x0808, 8, 0, 0x21, crc,
                              0xFFFFFFFF, 0xFFFFFFFF, len(raw), len(extra), 0, 0, 0, 0o100644 << 16, offset) + raw + extra)
    size = out.tell() - start
    out.write(struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, len(central), len(central), size, start, 0))
    return out.getvalue()


def tmb_bytes():
    contents = io.BytesIO()
    with zipfile.ZipFile(contents, "w", zipfile.ZIP_DEFLATED) as inner:
        inner.writestr("tachimanga.db", database_bytes())
        inner.writestr("pref.json", json.dumps({"reader": {"mode": "webtoon"}}))
        inner.writestr("prefs/1.plist", b"<plist version=\"1.0\"><dict/></plist>")
    meta = json.dumps({"version": 576, "createAt": BASE + 10 * DAY, "name": "Synthetic backup", "type": 0}).encode()
    return tachimanga_zip([("contents.zip", contents.getvalue()), ("meta.json", meta)])


# --- .tachibk -----------------------------------------------------------------

def varint(value):
    value &= (1 << 64) - 1
    out = bytearray()
    while True:
        byte = value & 0x7F; value >>= 7
        out.append(byte | (0x80 if value else 0))
        if not value:
            return bytes(out)


def field(number, wire, payload):
    key = varint(number << 3 | wire)
    if wire == 0:
        return key + varint(payload)
    if wire == 5:
        return key + payload
    payload = payload.encode() if isinstance(payload, str) else payload
    return key + varint(len(payload)) + payload


def tachibk_bytes():
    orders = {cid: order for cid, _, order, deleted in CATEGORIES if not deleted}
    body = b""
    for sid, source, url, title, library, cats, chapters in SERIES:
        manga = field(1, 0, source) + field(2, 2, url) + field(3, 2, title) + field(4, 2, "Artist " + title)
        manga += field(5, 2, "Author " + title) + field(6, 2, "About " + title)
        manga += field(7, 2, "Action") + field(7, 2, "Drama") + field(8, 0, 1)
        manga += field(9, 2, "https://img.example/" + str(sid) + ".jpg") + field(13, 0, (BASE - sid * DAY) * 1000)
        for order, (curl, name, read, mark, page, count, last, number) in enumerate(chapters):
            if not (read or mark or page or last):
                continue
            chapter = field(1, 2, curl) + field(2, 2, name) + field(3, 2, "Team " + str(sid))
            chapter += field(4, 0, read) + field(5, 0, mark) + field(6, 0, page) + field(8, 0, (BASE - DAY) * 1000)
            chapter += field(9, 5, struct.pack("<f", number)) + field(10, 0, len(chapters) - order)
            manga += field(16, 2, chapter)
        if sid == 2:  # packed form of the repeated category orders
            packed = b"".join(varint(orders[c]) for c in cats)
            manga += field(17, 2, packed)
        else:
            for category in cats:
                manga += field(17, 0, orders[category])
        for track_manga, sync, remote, track_title, track_url in TRACKS:
            if track_manga == sid:
                manga += field(18, 2, field(1, 0, sync) + field(4, 2, track_url) + field(5, 2, track_title) + field(100, 0, remote))
        if not library:
            manga += field(100, 0, 0)
        if sid in HISTORY:
            last = chapter_row(sid, HISTORY[sid])[6]
            manga += field(104, 2, field(1, 2, HISTORY[sid]) + field(2, 0, last * 1000) + field(3, 0, 60_000))
        manga += field(112, 2, "{}")
        body += field(1, 2, manga)
    for cid, name, order, deleted in CATEGORIES:
        if not deleted:
            body += field(2, 2, field(1, 2, name) + field(2, 0, order))
    for sid, name, _ in SOURCES:
        body += field(101, 2, field(1, 2, name) + field(2, 0, sid))
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, mode="wb", mtime=0) as handle:
        handle.write(body)
    return out.getvalue()


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else "Tests/AnimeCoreTests/Fixtures"
    for name, data in (("tachimanga-sample.tmb", tmb_bytes()), ("tachimanga-sample.tachibk", tachibk_bytes())):
        with open(os.path.join(folder, name), "wb") as handle:
            handle.write(data)
        print(name, len(data), "bytes")


if __name__ == "__main__":
    main()
