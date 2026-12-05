# Handoff for ChatGPT: AniNext catalog check results (version 0.62.17, build 172)

You are taking over from another assistant. The user will attach the export
from **Check the catalog (English)**, run on 0.62.17. Your job is to find and
fix the failures that are on **AniNext's side**.

**The user's rule:** fix only AniNext. Do not fix the Keiyoushi extensions,
and do not work around websites.

`HANDOFF.md` and `BUILD_STATUS.md` in the repo give the longer history. This
file is the short version for triaging one export.

---

## 1. What AniNext is

- AniNext (repo `goon-123/AnimeCompanion`, working branch `claude/0.62.6`) is an
  iOS app.
- It runs the published **Keiyoushi (Mihon/Tachiyomi) Android extension APKs,
  unmodified**. They run inside a Dalvik interpreter written in Rust:
  `Tools/MangaRuntime`. There is no Android system.
- Java, Kotlin, Android, OkHttp, okio, Jsoup and kotlinx.serialization APIs are
  re-implemented as Rust "natives".
- Every failure on AniNext's side is one of three things:
  - an API that isn't implemented,
  - an API that behaves differently from Android,
  - a runtime limit.

## 2. How the export is laid out

```
AniNext 0.62.17 (172) · catalog check · <date>
N of M checked sources read a chapter end to end.

Failed — AniNext side (n)      ← ours to fix
Failed — Website side (n)      ← HTTP errors, timeouts, verification
Failed — Source side (n)       ← extension stopped on the site's data (but see §4)
Failed — Your connection (n)
Needs website verification (n) ← user must solve Cloudflare/captcha manually
Read (n)
```

Each failure line has this shape:

`• <Source name> (<lang>, v<extension version>) — <step>: <message>`

The steps are, in order:

1. Package download and inspection
2. Popular list
3. Series details and chapters
4. Chapter pages
5. First page image

**The previous run** (0.62.16, before these fixes) read **285 of 715**:

| Section | Count |
|---|---|
| AniNext side | 63 |
| Website side | 222 |
| Source side | 109 |
| Needs verification | 36 |

184 of the 222 "Website side" failures were not the websites. They were GitHub
throttling the package downloads, shown as "Package download and inspection:
HTTP 403" or "… is busy". Release data is now cached for hours, and the check
stops at GitHub's limit. **If many "Package download" failures show up again,
that is a regression in `App/MangaCatalogCheck.swift` and
`Sources/AnimeCore/MangaRepositoryClient.swift`.**

## 3. How a message maps to a side

The runtime's error goes through `Tools/MangaRuntime/src/diagnostics.rs`,
which produces a diagnostic kind. The app turns that kind into a sentence
(`Sources/AnimeCore/MangaRuntimeIssue.swift`).

| Message in the export | kind | Side |
|---|---|---|
| "needs a runtime API that this build does not support… Missing support: X" | unsupportedAPI | AniNext |
| "AniNext's source runtime could not run part of this extension (X)" | runtimeGap | AniNext |
| "exceeded the device's execution limit" | executionLimit | AniNext (30M instruction budget, `lib.rs`) |
| "response exceeds the device's size limit" | oversized | AniNext (16 MB cap) |
| "could not read the website's response" | sourceResponse | Source (JSON shape, or a required field missing) |
| "The source says: “…”" / "The extension stopped while reading" | sourceError | Source |
| "The website answered HTTP N", "did not answer in time" | httpStatus / network | Website |

## 4. Source-side failures that may still be ours

"Source side" means an exception the extension didn't catch. Sometimes our own
runtime threw that exception, or fed the extension wrong data. Treat these as
suspects:

- **The message comes from AniNext itself, not from the extension.** Examples:
  - "Browser event limit exceeded" (our in-app browser bridge, `browser_compat.rs`)
  - "Stream closed", "line too long", "gzip failed"
  - Anything that names a Java type or quotes a sentence like a JDK error.

  Search for the text under `Tools/MangaRuntime/src` and
  `Tools/MangaRuntime/target/patched-dexvm/src`. If it is there, it is ours.
- **"Field 'x' is required for type with serial name 'y', but it was missing".**
  Real kotlinx throws this too, so it is usually the site. It is ours if the
  field really is in the response but our decoder missed it.
- **Crypto failures:** "GCM operation failed", bad padding, "invalid AES key".
  The cause may be our key exchange or an unsupported mode.
- **The same message on many unrelated sources**, or on every source of one
  theme (for example Madara or MangaThemesia). That points to a shared runtime
  behaviour, not a site change.
- **"Found nothing" or empty lists on a site that clearly has content.** This
  can be a Jsoup selector, regex or date-parsing difference in our natives.

The test for any of these: would the same extension, on Android in Mihon, get
past this point with the same response? If yes, it's ours.

## 5. Status as of 0.62.17

**Fixed in 0.62.17.** If one of these still fails, either the fix didn't work
on the device or the failure has a new cause:

- **APIs added:**
  - `java.math.RoundingMode` (about 25 sources), `Instant.fromEpochMilliseconds`,
    `MatchResult.range`, `GZIPOutputStream`
  - Kotlin `UString`/`Long` helpers, `IndexedValue`
  - Coroutine `Semaphore`, `CoroutineScope.cancel(msg)`
  - `YearMonth`, `DateTimeFormatter.parse(text, query)`, `Grouping.eachCount`
  - `TimeMark.hasPassedNow`, `android.util.LruCache`
  - Zone names (`z`) in date formats
- **Behaviour fixes:**
  - Hidden-page waits: Dream-Manga, InfinityScans.
  - Boxed numbers in decoded maps: Guya, Danke fürs Lesen, Hachirumi, Magical Translators.
  - A null inside `listOf(null, …)`: Pixiv.
  - n log n `sortedWith`: Kemono.
  - Large inline scripts in Jsoup `data()`: Ahri Gallery.
  - Okio `CipherSource` reads: Coolmic.
  - Nullable members for extensions that bundle kotlinx-protobuf: Manga UP!,
    Manga Million, BookWalker.
  - OkHttp `Headers` iterate as `Pair`s: Comikey.
  - AES/CTR through `cipherSource`: Philia Scans.
- **Classification:** missing-field errors now name the field. Runtime limits
  count as AniNext side.

**Known open issues on our side** (don't spend time rediscovering them):

| Source | Problem | What a fix needs |
|---|---|---|
| Lunar Manga | Its reader uses androidx.webkit `addDocumentStartJavaScript`, `addWebMessageListener` and `JsReplyProxy` | A bridge feature in `App/MangaRuntimeBrowser.swift` and `browser_compat.rs` |
| Coomer | Creator list is over the 16 MB response cap | Raise the cap in Swift (`App/MangaRuntime.swift`) and in the Rust limits together |
| Kemono | The full creator list is near the 30M instruction budget | Same area as Coomer |
| Pepper&Carrot | Needs `ProtoBuf.encodeToByteArray` (unsupported in the patched VM) | Encoding support |
| DLsite | `Unsupported charset: MS932` (no Shift_JIS decoder) | A dependency such as `encoding_rs` |
| emaqi | AES-GCM page decryption fails after the RSA-OAEP key exchange | Not reproducible offline |

These were not reproducible offline and need the site's real response:
Infinite-Scan, Leslie&Victims, Mangack, MadaraDex, DC Universe Infinite,
HNI-Scantrad.

## 6. How to fix one failure

**1. Get the APK.** It is a GitHub release asset of `keiyoushi/extensions`:
`tachiyomi-<lang>.<name>-v<version>.apk`. The extension index is at
`https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json`.

**2. Reproduce it offline.** Feed the extension a saved or hand-made response;
don't call the live site:

```sh
cd Tools/MangaRuntime
MANGA_DEBUG_APK=/path/x.apk \
MANGA_DEBUG_OP='{"op":"book","manga":{"url":"/series/1","title":"One"}}' \
MANGA_DEBUG_BODY=/path/response.html \
cargo test -q --release --lib debug_source_probe -- --ignored --nocapture
```

- **Operations:**
  - `{"op":"popular"}`, `latest`
  - `{"op":"search","query":…}`
  - `book` (details + chapters)
  - `pages` (with `chapter`)
  - `image`
- **Optional environment variables:**
  - `MANGA_DEBUG_ROUTES='part-of-url=/file|…'` serves a different file per URL.
  - `MANGA_DEBUG_HEADERS='Name: value|…'` adds response headers.
  - `MANGA_DEBUG_BROWSER='[{"type":"started","url":"$URL"},{"type":"finished","url":"$URL"}]'`
    scripts the in-app browser.
  - `DEXVM_TRACE=1` traces every call, which shows where an exception starts.
- **Disassemble a method:** run the `debug_disassemble` test with
  `MANGA_DEBUG_METHOD='Lpkg/Cls;.name'`.

**3. Fix it in `Tools/MangaRuntime/src/*_compat.rs`.**

- **Never edit `Tools/MangaRuntime/target/patched-dexvm/`.** It is the pinned
  interpreter.
- Override its natives from `src` instead:
  - Each module's `install` registers `NativeEntry`s.
  - They are installed in order in `src/lib.rs`; a later registration
    replaces an earlier one.
  - To wrap an original, read it from `vm.natives` into a `OnceLock`.
    `vararg_null_compat.rs` and `serialization_compat.rs` show the pattern.

**4. Add a regression test.**

- Put it next to the fix, or in `src/compatibility_tests.rs` with an APK from
  `target/fixtures`.
- Use only made-up ("owned") data. Never put copyrighted site content in tests.

**5. Check it.**

```sh
cd Tools/MangaRuntime
cargo fmt
cargo clippy -q --lib --tests
MANGA_TEST_APK_DIR=$PWD/target/fixtures cargo test -q --lib
```

Currently 306 tests pass and 5 are ignored. The fixture APKs in
`target/fixtures` are not in git: `scripts/test-manga-runtime.sh` downloads
them and runs the suite.

**6. Release.**

1. Bump `project.yml` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`) and
   `SafariExtension/Resources/manifest.json`.
2. Add a section at the top of `BUILD_STATUS.md` and update `HANDOFF.md`.
3. Commit and push to `claude/0.62.6`.
4. Build the IPA:
   `gh workflow run ios-build.yml --ref claude/0.62.6 -R goon-123/AnimeCompanion`.
   The unsigned IPA is the run's `AniNext-unsigned-IPA` artifact.

## 7. Interpreter quirks we already work around

- `filled-new-array` stores a null as `Int(0)` in an `Object[]`.
- Primitive serializers return unboxed values.
- `BuiltinSerializersKt.getNullable` returns its argument. Nullability exists
  only through `getElementDescriptor`.
- The garbage collector runs only between top-level calls, so Rust `Vec`s of
  object ids are safe inside a native.
- `NativeFn` is a plain `fn` pointer. Per-slot wrappers use const generics.

## 8. Rules

- **Never bypass Cloudflare, Turnstile or captchas.** Website verification
  stays manual, in the in-app browser.
- **Don't run automated requests against the manga sites.** Reproduce with
  saved or hand-made responses. If the user's export isn't enough to tell what
  a site sends, say so and ask the user to check it in the app.
- **Don't open pull requests unless the user asks.** Commit and push to the
  branch.
- **Keep the user's personal details out of commits, issues and requests.**

## 9. What the user wants back from the export

1. **Compare** with the previous run: read count, and the size of each section.
2. **List the AniNext-side failures, grouped by cause.** Give each one:
   - the missing API or behaviour,
   - the sources it affects,
   - the fix.
3. **List the suspects in "Source side"** (see §4) and say why each is suspect.
4. **Confirm or flag the 0.62.17 fixes** from §5 by name.
5. **Keep a short phone checklist** of what the user should verify after the
   next build: source, screen, expected result.
