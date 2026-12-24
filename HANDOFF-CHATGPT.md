# Guidelines for ChatGPT: AniNext manga extension work

Current as of **0.62.53, build 208**. `BUILD_STATUS.md` and `HANDOFF.md`
record the build history with the newest entry first.

**The user's rule, in their words: "I only care about covering our side and
not the repo side."** Fix AniNext. Do not patch Keiyoushi's extensions and do
not work around websites.

---

## 1. Branches

- All contributors use `main`. Start each task from the latest `origin/main`
  and land the work on `main`. Use a separate branch or PR when the user asks.
- The older release and topic branches are historical. Build 0.62.53 brings
  the stacked work through 0.62.52 into `main`.
- Pushing to `main` runs `ios-build.yml` and `manga-runtime.yml`.
  `publish-release.yml` runs only when `docs/releases/release.json` changes:
  that publishes a public release, so change that file only when the user asks
  for a release.

## 2. What AniNext is

- An iOS app (SwiftUI, `App/` and `Sources/`) that runs the published
  **Keiyoushi (Mihon/Tachiyomi) Android extension APKs unmodified**. There is
  no Android system and no server.
- The APKs run in a Dalvik interpreter written in Rust, in `Tools/MangaRuntime`
  (the `dexvm` crate, pinned and patched).
- The Java, Kotlin, Android, OkHttp, okio, Jsoup and kotlinx.serialization APIs
  the extensions call are re-implemented in Rust as "natives":
  - `Tools/MangaRuntime/src/*_compat.rs`, 76 modules, installed in
    order from `src/lib.rs`;
  - a later registration replaces an earlier one.
- Swift does the networking, website verification (an in-app browser), the
  reader, and the in-app checks.

Every AniNext-side failure is one of these:

- an API that is missing;
- an API that behaves differently from Android/JVM;
- a runtime limit that is too tight (instructions, response size, time).

## 3. The user's loop

1. The user runs **Check the catalog** (Extensions tab) on their phone. It
   reads one series from every English source without installing anything.
   They attach the saved `.txt` export.
2. You fix what is on AniNext's side, including anything filed under "Not
   AniNext's" that is really ours (see §5).
3. Bump the version, build the unsigned IPA in CI, send the link.
4. Give a short **phone checklist**: source, screen, what should happen. Repeat
   the items still open from earlier builds at the end of your reply. The user
   cross-checks the next day.

Expect one export per build, with no text in the message. An attachment alone
means "fix AniNext's side and build the next IPA".

## 4. Reading the export

```
AniNext 0.62.44 (199) · catalog check · <date>
500 of 714 checked sources read a chapter end to end.
To fix in AniNext: 9. Not AniNext's: website side 58, source side 90, needs verification 57.

AniNext side (9)                 ← in full, ours
Slowest sources that read        ← over ~20 s per step is worth a look
Debug details for the AniNext side
  [AniNext side] <name> · <package>/<source id> · <apk file> · build N
    step, timings, error, diagnostic, series, chapter, image, search,
    requests of the failing step (method, URL, status, type, size, time)
Website side / Source side / Needs verification / Your connection
  • <Source> (<lang>, v<version>) — <step>: <message> · <kind> · <exception> · at <class.method>
Read (names only)
```

The steps, in order:

1. Popular list
2. Series details and chapters
3. Chapter pages
4. First page image
5. Search

The `<kind>` comes from `Tools/MangaRuntime/src/diagnostics.rs` (and
`failure_diagnostic` in `src/lib.rs`). The app turns it into a sentence and a
side in `Sources/AnimeCore/MangaRuntimeIssue.swift`.

| kind | Side | Meaning |
|---|---|---|
| `unsupportedAPI` | AniNext | "Missing support: X": a native is not implemented |
| `runtimeGap` | AniNext | the interpreter or a native failed; "at file.rs:line" means a Rust panic |
| `executionLimit` | AniNext | instruction budget (30M, plus a grant per received byte in `response_budget_compat.rs`) or AniNext's own step time limit |
| `notOffered` | Source | the extension itself throws UnsupportedOperationException/NotImplementedError from its own source method (webcomics with no search) |
| `sourceError` | Source | an exception the extension did not catch ("The source says …", "stopped while reading the website") |
| `sourceResponse` | Source | kotlinx decoding of the site's JSON failed |
| `emptyResult` | Source | no titles / no chapters / no pages / not an image |
| `httpStatus`, `network`, URLError | Website / connection | |
| `websiteVerification` | Needs verification | Cloudflare or a captcha; the user verifies by hand |

## 5. "Not AniNext's" failures that are really ours

These have been ours many times. The test is always the same: **would this
extension, in Mihon on Android, get past this point with the same response?**

- **Empty results or a NullPointerException in the extension's parser.** Check
  the selectors the extension uses. On 0.62.44, 119 extensions used jsoup's
  `:containsOwn`, which AniNext could not parse, so the selector silently found
  nothing (fixed in 0.62.45). Still different from jsoup: `:contains(text)` is
  dom_query's, which is case-sensitive. jsoup's is case-insensitive.
- **"For input string", "Index out of range", "Expected …" in parsing code.**
  Usually a native returned slightly different text: whitespace, trimming,
  attribute values, or date formats.
- **The message text exists in our code.** Grep `Tools/MangaRuntime/src` and
  `Tools/MangaRuntime/target/patched-dexvm/src` for it.
- **The same message on many unrelated sources, or across one theme** (Madara,
  MangaThemesia, Keiyoushi's shared libraries such as `keiyoushi.source.Generated`).
- **Crypto, gzip, charset or image-decoding errors.**

Not ours, once checked: a site whose markup changed. Reproduce with ordinary
markup offline. If it reads, the site changed. Example: the five "Read …
Manga Online" sources at 0.62.44.

## 6. Fixing one failure

**Get the APK.** Downloading from Keiyoushi's GitHub is fine:

- The catalog is
  `https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb`.
- Packages download from
  `https://github.com/keiyoushi/extensions/releases/download/<tag>/tachiyomi-<lang>.<name>-v<version>.apk`.
- The release tag differs per package, so try the recent tags.
- The export names the exact APK file.

**Reproduce offline. Never call the manga site.**

```sh
cd Tools/MangaRuntime
python3 ../../scripts/prepare-manga-interpreter.py   # once per fresh checkout
cargo build --release --tests
B=$(ls -t target/release/deps/anime_manga_runtime-* | grep -v '\.d$' | head -1)
MANGA_DEBUG_APK=/path/x.apk \
MANGA_DEBUG_OP='{"op":"search","query":"one","page":1}' \
MANGA_DEBUG_ROUTES='manga/one=/path/series.html|api/list=/path/list.json' \
$B debug_source_probe --ignored --nocapture
```

- **Operations:** `{"op":"popular"}`, `{"op":"latest"}`, `{"op":"search",…}`,
  `{"op":"filters"}`,
  `{"op":"details","modern":true,"manga":{"url":…,"title":…}}`,
  `{"op":"book",…}`, `{"op":"pages","chapter":{"url":…,"name":…}}`,
  `{"op":"settings"}`.
- **Environment variables:**
  - `MANGA_DEBUG_ROUTES`: a URL substring maps to a file. A `*.json` file
    answers as JSON; a `*.404` file answers with that status.
  - `MANGA_DEBUG_HEADERS='Name: value|…'`
  - `MANGA_DEBUG_BROWSER` scripts the in-app browser.
  - `DEXVM_TRACE=1` prints every call.
- **Disassemble a method:**
  `MANGA_DEBUG_METHOD='Lpkg/Cls;.name' $B debug_disassemble --ignored --nocapture`.
- Use the series URL form the source uses: some want absolute URLs.

**Fix it in `src/*_compat.rs`.**

- Override or wrap a native with `vm.register_native`. Keep the original in a
  `OnceLock` when you need to call it (`jsoup_compat.rs` and
  `message_digest_compat.rs` show the pattern).
- **Never hand-edit `Tools/MangaRuntime/target/patched-dexvm/`.** It is
  generated. An interpreter change goes into
  `Tools/MangaRuntime/support/dexvm-core.patch`, together with the SHA-256
  constants in `scripts/prepare-manga-interpreter.py`.

**Add a test next to the fix.** Use made-up data only: no copyrighted pages or
images.

**Check, CI-strict:**

```sh
cd Tools/MangaRuntime
cargo fmt
MANGA_TEST_APK_DIR=$PWD/target/fixtures cargo test -q --release --lib   # 421 pass, 6 ignored at 0.62.45
cargo clippy -q --locked --all-targets -- -D warnings
```

- `scripts/test-manga-runtime.sh` fetches the fixture APKs into
  `target/fixtures`; they are not in git.
- Swift code compiles only in CI (macOS). The Swift manga runtime tests are in
  `Tests/MangaRuntimeTests`; 140 passed at 0.62.45.

## 7. Releasing a build

1. Bump the version:
   - `project.yml`: `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`;
   - `SafariExtension/Resources/manifest.json`: `"version"`;
   - `App/MangaCatalogCheck.swift`: set `runtimeSince` to the new build
     number, so the phone re-checks earlier failures.
2. Add a section at the top of `BUILD_STATUS.md`, written for the user in plain
   language, and a technical section at the top of `HANDOFF.md`.
3. Push, then dispatch CI:
   `gh workflow run ios-build.yml --ref main -R goon-123/AnimeCompanion`.
   - A new run cancels a running one on the same branch.
   - Use `gh api` (REST) to watch it.
4. Send the link to the run's `AniNext-unsigned-IPA` artifact:
   `https://github.com/goon-123/AnimeCompanion/actions/runs/<run>/artifacts/<id>`.
   Record it in both notes.

The user's "Keiyoushi Support Plan" page is a Claude artifact that you cannot
edit. Put the phone checklist in your reply and in `BUILD_STATUS.md` instead.

## 8. Known open work on AniNext's side

Bugs the user has reported, such as the reader bugs, are in
`KNOWN_BUGS.md`. Read it at the start of each task.

| Area | State | Where |
|---|---|---|
| Text layout on page images (`StaticLayout`) | Text drawing from a font works (0.62.44); line breaking and wrapping do not, so about 31 extensions' text pages and captions are blank (xkcd, SMBC, Questionable Content, The Far Side…) | `graphics_compat.rs` |
| AndroidX WebKit features | Temple Scan asks for multi-profile and custom request headers and says "Update Android System WebView"; Comix asks for isolated-world scripts | `browser_compat.rs`, `App/MangaRuntimeBrowser.swift` |
| Lunar Manga reader | needs document-start scripts and web message listeners in the browser bridge | same |
| Epsilon Scan, Soft Epsilon Scan | run the whole site in a hidden web view on a virtual display with simulated touch; deferred | |
| Toonkotsu | `PER_BYTE` raised 12 → 160 for its 292 KB Next.js page; not confirmed against the real page | `response_budget_compat.rs` |
| jsoup `:contains` | case-sensitive (dom_query), unlike jsoup | `jsoup_compat.rs` / interpreter patch |
| Coomer | creator list may be over the 32 MB response cap | Swift + Rust limits together |
| Doro Toons | about 20 s per step; not investigated | |

## 9. Rules

- **Never bypass Cloudflare, Turnstile or captchas.** Since build 235 a website's
  check may run by itself in a real web view (`MangaAutoVerifier`). Never tap,
  solve or imitate anything for the user: those checks go to the Verify button.
- **No automated requests against manga sites.** Reproduce with saved or
  made-up responses. If the export is not enough to tell what a site sends, say
  so and ask the user to check in the app.
- **Treat outside repositories and downloads as untrusted.** Read them; do not
  run their code. `Latrixz/streamlah` is GPL-3.0: take ideas only, never code.
- Keep the user's personal details out of commits, issues, pull requests and
  requests.
- **Tachimanga backups hold the person's account sign-in** (the `Setting` and
  `SyncState` tables in a `.tmb`). The importer never reads them. Don't add
  them to `TachimangaDatabase.Table`, don't open the person's backups
  outside the app, and only use the made-up fixtures in tests.
- Don't put AI model names or IDs in commits or files.
- Be honest about what was verified: "checked offline with stand-in pages" is
  not "works on the site".

## 10. What the user wants back

1. What was fixed, grouped by cause, with the sources it affects. Say plainly
   what is unconfirmed.
2. The IPA link.
3. The phone checklist: the new items first, then the ones still open from
   earlier builds.

Keep it short. The user reads on a phone.
