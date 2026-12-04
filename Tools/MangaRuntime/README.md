# On-device Keiyoushi extensions and webtoon reader

Settings → Manga extensions accepts `https://keiyoushi.github.io` and the official repository/install-link variants. It reads the current gzip/protobuf v2 catalog; the obsolete JSON list is never used. Search, language/mature-source filters, manual installation/updates, enable/disable, removal and catalog refresh are included. Cached catalogs remain available when a refresh fails.

The runtime is bundled into the iPhone/iPad app. It interprets each downloaded APK's DEX bytecode locally using the pinned Apache-2.0 `dexvm` dependency. There is no Android device, Java process, Suwayomi server, JIT entitlement or remote source-execution service. The interpreter has explicit classic and 1.6 coroutine API paths. Swift owns HTTPS requests and filesystem writes. Package hashes are checked against the official published release inventory before execution; the APK's package/version must match the selected catalog entry. This is integrity verification over HTTPS, **not an implementation of Android APK signer verification**.

Installation enumerates the actual bytecode's sources before saving. Updating writes a new content-addressed APK and atomically replaces saved state before removing the old file. Corrupt state is preserved instead of overwritten. Cancellation, request/depth/instruction/response-size limits and fresh contexts keep source work off the UI thread. Extensions have no guest filesystem, process or environment access. HTTPS is limited to public-looking DNS names on port 443, including redirects; this is not a DNS-rebinding defense or an OS process sandbox. Each operation has its own ephemeral, credential-free URLSession; no Safari cookies or app account credentials are supplied.


To use this runtime in another app, see [EMBEDDING.md](EMBEDDING.md): the C API, command JSON, HTTP callback, results and how to keep sources updated from a repository.

## Compatibility and reader scope

This is an **experimental extension layer**, not a universal compatibility claim. Matching extension API versions establishes eligibility to try a package, not full support for every source. The manager explicitly labels this distinction. Manga provides source popular/latest/search catalogs, cover grids, combined title details/chapters, a local library and reading history, and a continuous vertical webtoon reader. Private website sessions and extension-driven JavaScript are available; downloads and AniList manga tracking are not included.

Source catalogs offer a settings gear. The installed APK's preference definitions supply native switches, lists, multi-select lists and text fields; unsupported custom controls stay disabled. Typed values are bounded, saved to a separate per-source Keychain item, and seeded into `source_<id>` before source constructors run in every fresh VM. Commands verify the selected source identity before executing. Saved settings affect image cache identity as well as browsing, chapters, pages and images. String sets use a lossless in-memory codec for newline/empty entries rather than the pinned host's newline joining. Save, Cancel and restoring defaults are explicit; unreadable/future storage is kept. Preference button actions, Android-specific change listeners, source-written state across operations and browser authentication are not implemented by this settings screen.

The reader retains source page-array order, including when a source's `Page.index` differs. Its image command keeps the original page URL/metadata while resolving an empty image URL lazily, then runs the source's `imageRequest`, headers and client/interceptors. URL fragments remain available to the source (for example, image decryption keys) and are removed only at the HTTP callback boundary. The Okio host executes interpreted `Source.read` overrides rather than exposing their untranslated backing bytes. Bounded mutable cursor segments support seek/next/close and commit byte changes back to the buffer, allowing extension-owned streaming transforms to run. Real MANGA Plus XOR tests cover multiple read chunks and a key length that does not divide the chunk size. Covers use the same image path. Classic detail/chapter calls share one VM; modern sources use their combined manga-update API. The image pipeline rejects undecodable data, isolates caches by source and installed package hash, bounds encoded/decoded caches and bitmap area, slices long strips for display, and retains only page views near the viewport. Page retries do not advance saved progress. Chapter completion requires every image to have loaded and the reader to reach the final image's bottom.

Jsoup string `select`/`selectFirst` calls support regex-valued `[attribute~=pattern]` tests rather than CSS's incompatible whitespace-word meaning. Regex tests are bounded and temporarily marked for the existing selector engine, preserving combinators, receiver scope, source DOM/node identity and image order. Markers are removed before returning to source code, including on errors. Weeb Central's owned page fixture deliberately uses an Alpine object expression and an unrelated image section; the earlier literal `x-data="scroll"` fixture masked this compatibility bug. Other less common Jsoup APIs may still need host work.

Saved reading data is versioned JSON written atomically, separate from extension installations and anime/AniList data. Identity includes extension, source and original title URL. Positions include chapter, page and a normalized position within the source image; failed saves retain the previous file. Library saves, source pins, recent sources, read states and reader appearance persist on this device.

Verification includes real legacy APK metadata and request/HTML parsing; real 1.6 APK metadata; Commit Strip 1.6.0's own catalog/detail code; Weeb Central 1.6.25's details, dated chapters, long-strip page requests and source image requests against owned HTML; MangaPill and CuuTruyen's page parsing; MANGA Plus 1.6.67's real protobuf catalog, title details, dated chapters, pages and source image headers against owned messages; the live Keiyoushi catalog. MANGA Plus previously failed at nested descriptor lookup. Shared generated/primitive/list descriptors, decoder defaults and exact buffered reads now allow those owned flows to execute. Truncated data remains an error. Byte-array serializer identity is available for protobuf type checks; general byte-array serialization and collection merge operations remain explicit unsupported operations. This is not full kotlinx.serialization coverage.

Weeb Central's earlier regression reproduces a missing `Instant.Companion` field and swallowed async task failures. The host supplies that Kotlin companion and retains task exceptions through `await`, without swallowing VM limits. Live probes found HTTP 403 responses from MangaPill/CuuTruyen and a “Site Unavailable” response from Weeb Central in this environment; the user subsequently confirmed Weeb Central working on their phone. Owned replay tests are not live compatibility certification for the other sources. Authenticated/challenged sources and less common host APIs need further runtime work. No copyrighted chapter/image fixtures or extension APKs are bundled in the production app.

The interpreter is prepared from the exact upstream revision by `scripts/prepare-manga-interpreter.py`. The build/test scripts run this automatically; run it before invoking Cargo directly in a fresh checkout. The generated checkout lives under ignored `target/patched-dexvm`, keeping Cargo's shared cache untouched. Preparation verifies the revision, complete tracked delta and each patched-source SHA-256. The reviewable `support/dexvm-core.patch` corrects primitive defaults, long shift operands, full 16-bit `instance-of` type indexes, typed native null references, native reentry depth, boxed range collections and generic string joins. Range expansion is budgeted and bounded. Tests cover larger real APKs, type indexes through 65535, boxed characters, literal escaping, null strings, reverse list iteration, offsets, 64-bit atomics, reentrant locks and catchable optional-class lookup failures.

## Shared compatibility update (build 43)

Current MangaDex 1.6.0, MangaFire 1.6.34 and ManhuaUS/Madara 1.6.60 execute their actual popular-catalog code against owned API/HTML responses and return entries with covers. Earlier builds failed before their first HTTP request: wrong type indexes, missing APIs, unboxed characters, incorrect receiver arguments, and HTTP responses not implementing Closeable. These are shared host/bytecode fixes, not per-site scrapers. Native iPhone/iPad tests use the same packages and owned data. Eleven published APKs are checksum-pinned in the test downloader; production contains none.

Source HTTPS transport now preserves per-package/per-source cookies between operations and handles additional HTTP verbs. Cookies follow host/domain/path/expiry rules, are cleared on removal, never come from Safari or the app's shared cookie storage, and remain memory-only. A source's globe button opens an isolated nonpersistent WebKit profile for user-completed login/verification; Use session imports that profile's cookies and retries. A website may still reject URLSession even after verification. Embedded Android WebView execution, source-owned Android browser clients and arbitrary platform UI are **not** supplied by this sheet. Comix 1.6.54 still fails on missing Android DisplayMetrics/browser APIs; do not mark it supported or report this as universal compatibility.

For a reproducible development audit, build the cdylib and run `python3 scripts/audit-manga-extensions.py`. It downloads the current gzip/protobuf index, selects independently published packages and verifies published APK hashes. The default empty owned HTML is a pre-network/API probe, not a successful catalog assertion. `--owned-response PATH` exercises an owned parser response. `--live` performs only public catalog requests; it never downloads chapters or page images and does not certify on-device availability.

## Extension browser bridge (build 44)

Version 0.22.0 connects Android WebView loads, page callbacks, JavaScript evaluation and JavaScript interfaces to an on-device WKWebView using the same private per-package/per-source profile as the globe button. Guest callback objects remain inside the VM, including R8-renamed classes. A bounded event pump completes deferred results, schedules Handler callbacks and preserves virtual main/worker contexts; cancellation closes browser views. Browser cookie changes are reconciled against the initial native-cookie snapshot, preserving later native HTTP additions, updates and deletions instead of replacing the whole jar. Local storage reads load an empty page with the source origin, so Manga UP!'s token lookup does not fetch its website. Cubari's catalog reflects its own browser history/pins; an empty history can legitimately return no entries.

Main document and JavaScript fetch requests can invoke the APK's request interceptor and return its custom response. Browser scripts run through WebKit; no site parser or catalog response is supplied by the production host. Browser JavaScript/storage/image settings, public-host navigation, content rules, event/body bounds and isolated credentials accompany this bridge. It does not supply arbitrary Android UI, native touch simulation, Chromium boundary/reply APIs or interception of every resource/XHR request. A website may still require explicit login/verification, reject WebKit, or change its behavior.

Shared fixes also cover URI string values, WebView's ViewGroup ancestry, missing framework/functional types, empty R8-inlined Okio buffers, duration units and JSON object decoding. Object decoders visit fields by name and leave absent optional properties to the APK's generated defaults; they no longer assume every field is present in descriptor order.

The current Comix 1.6.54, Cubari 1.6.0 and Manga UP! 1.6.3 APKs return owned catalog entries with covers through their real callbacks and JSON/protobuf parsers in Rust. Thirteen test-only APKs are checksum-pinned. Native tests additionally exercise actual WebKit through the C bridge, local-storage retention/isolation, an intercepted fetch response and clearing an active profile without restoring old cookies. Resource-filter tests compile both image-policy variants with WebKit; its restricted URL-filter grammar requires separate suffix rules rather than regex alternation. Supplied documents retain their source origin via WebKit's simulated-request API. Native CI results are recorded in the follow-up PR; controlled data is not certification of live websites, logins, purchased chapters or all-extension compatibility.

## JSON, chapter metadata and HiperDex (build 45)

Version 0.23.0 fixes nullable JSON primitive/builder overloads, the JsonNull singleton and content contract, JSON element string output, JsonElement serializer dispatch, configured Json factories, and sealed JSON subtype selection/default deserializers. Float primitives keep Kotlin's shortest round-trip decimal instead of widening binary rounding errors into chapter queries. These are stable runtime APIs; no obfuscated APK class names or website parsers are patched. OkHttp query components encode reserved/Unicode data, distinguish encoded input, preserve fragments and support replacement/removal and decoded lookup.

HiperDex 1.6.89 now executes popular/latest/search and its real DTO details/chapter/page serializers against owned responses. Tests verify IDs, fractional/duplicate-number chapters, dates, ordered image URLs, null filters, source-selected content ratings, its 401/homepage retry and its browser request-header recovery callback. NamiComi 1.6.0 returns an owned entry/cover/author with a custom Json instance and sealed relationships, including its own unknown-subtype fallback. Fifteen test-only APKs are integrity-pinned.

Chapter metadata stays opaque to the host. Source-provided memo JSON and chapter numbers survive Swift encoding and are restored to a fresh SChapter before invoking the source's reader. Memo size/depth and integer fidelity are checked; malformed data fails without HTTP. Dalvik float/double comparison instructions read raw constant register bits correctly (including NaN bias), preventing a positive chapter number being ignored in favor of a numeric URL ID. The exact core patch and generated source hashes are verified; only known old generated versions are migrated, with their directories preserved.

Native regressions exercise HiperDex's actual APK and real WebKit with an owned HTML request, then verify the source retries with its captured headers. Controlled data is not certification of live access, physical-device behavior, paid content or all sources. Build 47 addresses the audited Comic Fury date-builder, Comics Kingdom reflection and Project Suki property-delegate gaps below; additional serialization configurations and full XHR/resource interception remain incomplete.

## Additional source readers (build 47)

Keep float/double arithmetic types in the DEX decoder, including normal/two-address operations and raw-constant unary conversions. Generic arithmetic must reinterpret constant register bits according to the instruction, rather than treating float/double constants as integer operands. Tests include typed/raw combinations, signed zero, infinity and NaN; the real Comics Kingdom compact reader exercises the original failure. Cache preparation accepts only exact known earlier generated states, preserves them on migration and rejects unknown edits.

Shared host APIs now include actual guest-field reflection with public/inherited access rules, Kotlin property-delegate types, regex capture-group collections (null unmatched groups, empty captures and UTF-16 ranges), sequence/Jsoup-attribute iteration, boxed UInt comparison, URI relativization and JSON Map/List interfaces with fresh JsonArray construction. Date builders retain case-insensitive parsing and optional patterns/English month names; validated Gregorian dates and explicit fixed offsets replace the old unconditional +07:00 midnight conversion. The date parser supports a bounded subset, not general Java patterns, named-zone/DST rules, or pre-epoch LocalDate.

Nineteen APKs are checksum-pinned for tests only. Comic Fury's real catalog/cover, combined details/dated chapters, ordered pages and image request pass with owned data. Comics Kingdom additionally covers compact and individual chapter settings. Project Suki covers catalog/cover, its actual POST page API, capture-based numeric sorting and images. MangaBuddy/MangaK covers catalog/cover, Next.js reader extraction and images. Project Suki/MangaK combined title updates remain outside this verified coverage. No website-specific host parser or source response is added to production.

All 80 project Rust tests pass locally. Three native Swift/C/Rust tests reuse these responses, and the retained iPhone/iPad reader suite includes source-name/error/retry coverage. Host-generated diagnostics contain only a known category and sanitized standard-library class name; raw VM exceptions stay private. The reader can open its source's existing private website session and retry after **Use session**. Native results and IPA status are tracked in `BUILD_STATUS.md`. These offline tests do not certify live website access or universal extension compatibility.

## HentaiNexus decoder compatibility (build 48)

Version 0.25.1. HentaiNexus 1.6.20's actual reader fails first because Jsoup string selectors do not understand :containsData(...), then because Kotlin `ByteArray.slice(IntRange)` is missing. Support raw script/style/comment data, case-insensitive data matching, combinators/receiver scope and `Element.data()` without treating ordinary visible text as raw data. Retain temporary-marker cleanup and node/text/instruction bounds. Byte slices return boxed signed bytes, preserve the input, accept empty ranges, reject invalid nonempty indices and bound expansion before allocation.

Twenty APKs are checksum-pinned for tests only. New owned fixtures exercise the extension's popular/latest/search, details and dated chapter, encoded page metadata, image order/transport, image-quality preferences, empty readers and malformed/missing-quality failures. The APK performs its own decoding; production gains standard host APIs, with no source-specific decoder. Two native Swift/C/Rust tests replay the same fixtures. A Linux CI job provides faster feedback alongside the retained iPhone/iPad and IPA workflows.

The catalog replay already passed on build 47's runtime; this change does not establish the cause of the device's loading spinner or certify live website availability. Authentication, website changes and other unimplemented extension APIs remain possible separate failures. Validation status is tracked in `BUILD_STATUS.md`.

## Catalog-wide compatibility audit (build 49)

Version 0.25.2 adds a separate, reproducible development audit. The frozen v2 catalog at `b00de1d361ab08eb38567ecacfd267c154130592` contains **1,444 APKs**. The build-48 baseline inventories every APK and executes **15,190 offline operation probes**, enumerating **2,221 source instances**. This is broader failure discovery, **not** 1,444 working sources.

The audit exports the actual runtime's registered APIs and parent relationships, reads bounded DEX method declarations/references, verifies published release SHA-256 values, and isolates each APK's metadata/settings/popular/latest/search/book/pages/image preflights. HTTP receives only owned empty HTML; browser calls are marked as requiring the WebKit harness. Guest filesystem/process/environment access remains denied. Processes have memory/CPU/wall-clock limits. Reports never retain request URLs, tokens, cookies, guest response strings or raw exception text.

Static unmatched references are candidates, not confirmed missing implementations: abstract methods may dispatch to guest code and shim constructors can be implicit. A successful empty-response probe only means that exercised path accepted its owned response. An unclassified failure can be a fixture limitation. None of these outcomes is live certification.

`support/compatibility-fixtures.json` links exact APK hashes and source indexes to named passing Rust tests. The report marks complete owned flow only when popular catalog, details, chapters, ordered pages and image transport all have evidence. Other stages remain partial or untested; results are never transferred across APK updates or across source languages. Settings evidence requires actual schema extraction, not merely supplying preference values to a reader. Five current-catalog source instances have complete owned-flow evidence at the baseline; older pinned APK results are retained separately as historical evidence.

The first audit identifies missing `DateTimeFormatter.ofPattern(String)` on 75 packages, an optional Android settings binding type on 119, indexed-value components on 17 and typed set arrays on 7 (overlapping packages). Build 49 adds the shared overload/type/collection contracts. Typed arrays preserve the requested component type, reuse sufficiently large arrays, null-terminate reused buffers and reject incompatible elements. Android EditText callbacks remain explicitly unsupported; loading their interface does not create Android UI. HentaiNexus now has a separate real-APK schema regression, exposing its previously untested typed-set-array path. Schema-only Android listeners/dialog labels/on-off summaries no longer overwrite default values, and EditText enabled state is preserved. These setters do not run Android UI callbacks.

HTTP request bodies now cross Rust/C/Swift as optional base64-encoded **raw bytes**, preserving binary, NUL, empty and absent bodies. UTF-8 text remains available for existing text-only fixtures and internal browser messages. Custom RequestBody serialization invokes its own content-type/writeTo methods; failures stop before HTTP. Both legacy and normal call paths, content-type precedence, malformed base64 and the existing one-megabyte body limit have dedicated regressions. This is a transport correction, not evidence that every binary-API website works.

Run the audit in Linux after exporting inventory during the real regression suite:

```bash
set -o pipefail
mkdir -p build/manga-audit
MANGA_RUNTIME_INVENTORY="$PWD/build/manga-audit/runtime-inventory.json" \
  bash scripts/test-manga-runtime.sh 2>&1 | tee build/manga-audit/tests.log
MANGA_TEST_APK_DIR=Tools/MangaRuntime/target/fixtures \
  python3 -m unittest discover -s scripts/tests -p test_manga_audit.py -v
python3 scripts/audit-manga-compatibility.py --workers 4
# Optional bounded investigation of selected current packages:
python3 scripts/audit-manga-compatibility.py --packages en.hentainexus all.mangadex
```

The Manga compatibility audit workflow publishes `compatibility.md`, its machine-readable matrix and the actual host API inventory for each run. Reports retain frozen catalog/index/release-manifest hashes, runtime revision, test-log hash, incomplete cells and version-specific evidence. Production carries no audit-only command, APK corpus or source fixture. See [BUILD_STATUS.md](../../BUILD_STATUS.md) and PR #30 for measured post-fix results.

## JSON and Kotlin type compatibility (build 50)

Version 0.25.3 targets three shared gaps in the build-49 audit: the canonical `JsonElementSerializer` class (30 packages), `KType.getClassifier` on the old Java Class stand-in (25), and JSON map encoding (23). These groups overlap across 60 packages. Removing their first observed missing API is not evidence that all 60 sources work.

Supply canonical, rooted JSON tree serializers with element-shape checks, typed/erased dispatch and descriptor children/kinds. Retain MapSerializer's key/value serializers, invoke real child/DTO serializers, preserve map insertion order and 64-bit JSON integers, and reject structured object keys and non-finite values. Bound map native reentry, tree depth and work; guest errors stay catchable while VM limits remain fatal. Preserve bundled descriptor-kind implementations and constructors. Generated descriptor optional flags now come from the serializer's actual `addElement` calls.

Replace the lossy Kotlin type-token stand-ins with GC-traced classifier/argument/nullability/projection objects. Cache KClass wrappers on the VM's rooted Java Class objects so existing polymorphic-module registrations still match. Type/projection equality, variance, JVM class mapping and nullable generic arguments have host regressions. This is lightweight JVM type-token support, not arbitrary Kotlin reflection. A boxed-Boolean predicate regression fixes a separate `removeAll` panic exposed by the real AllManga client. Source-model JSON memo getters initialize their non-null empty defaults without overwriting existing values; this does not add title-memo persistence across host operations.

Two additional published APKs are checksum-pinned in test-only storage:

| Extension | Exact-version owned-fixture evidence |
| --- | --- |
| FlameComics 1.6.1 | Popular/latest/search, details, dated fractional chapters, map-ordered pages, image transport |
| AllManga/AllAnime 1.6.29, source 0 | Popular catalog, generated GraphQL request encoding including a nested Boolean map, details and dated chapters; reader/browser flow not established |

Rust and native Swift/C tests reuse neutral owned responses, never real chapter content. All 107 Rust tests and 10 audit parser/evidence/privacy tests pass locally. A selected audit inventories all 60 associated packages and executes 658 probes over 170 enumerated source instances; none of the three original gaps appears in exercised paths. Deadlines leave 583 operation cells unexecuted, and empty-response failures remain explicit. Native iPhone/iPad, full-catalog and IPA results remain pending hosted CI. Further date/time, Kotlin/Android and serializer APIs remain incomplete; no live-source or universal compatibility claim is made.

## Calendar and time-zone compatibility (build 51)

Version 0.25.4 addresses the shared ChronoField, formatter-zone and weekday gaps found in the build-50 audit, plus the related LocalDate formatting and legacy TimeZone conversion APIs. The six observed groups overlap across 54 packages. Registered APIs and generic empty-response probes remain discovery evidence; only the exact APK/source fixtures below establish the stated flows.

Formatter builders retain bounded defaults at their actual parse positions, and toFormatter/withZone copy their state and GC-traced zone references. ChronoField and DayOfWeek are canonical enum objects. Supported numeric/English date patterns include optional groups, quoted literals, month/weekday names, fractional seconds and offset formatting. Invalid calendar dates and incomplete parses fail explicitly. LocalDate/LocalDateTime retain local fields; formatter zones apply to instants and zoned values. Zoned parsing requires a supported pattern and an explicit formatter zone.

The Swift host supplies `timeZoneID` on every command; older/offline callers default to UTC. Pinned chrono 0.4.45 and chrono-tz 0.10.4 provide compiled-in TZDB 2025b rules without guest filesystem/environment access. Zone IDs and fixed offsets are validated. Local midnights, skipped dates, DST gaps, overlaps and calendar-day arithmetic use real rules, retaining preferred overlap offsets when available. Duration arithmetic and truncation preserve the zone and check overflow. Dependency license notices enter the existing generated app notices. Additional java.time methods, resolver styles, non-English text, sub-millisecond precision and pre-1970 LocalDate remain incomplete.

| Extension | Exact-version owned-fixture evidence |
| --- | --- |
| Death Toll Scans 1.6.6 (FoolSlide), source 0 | Popular, details, current-year defaults and leap-day chapters in UTC/Los Angeles, ordered pages and image transport |
| Dynasty 1.6.1, source 0 | Popular, details, UTC chapter date on a Los Angeles host, ordered JSON reader pages and image transport |
| Hiveworks 1.6.2, source 0 | Latest URL derived from the actual calendar weekday, parsed owned title; full reader unverified |

The complete flows also verify shared Jsoup Element/Document.toString outer-HTML behavior and fresh OkHttp URL builder initialization/required-component checks. All 118 Rust regressions and 10 audit parser/evidence/privacy tests pass locally. The final targeted audit inventories 54 packages, enumerates 56 sources and runs 434 bounded offline probes with no unexecuted operation cells. None of the six original API gaps appears in exercised paths; further clock, formatter, TLS and serializer APIs remain. Three native Swift/C/Rust tests share the same neutral fixtures. Native iPhone/iPad execution, full-catalog scanning and unsigned IPA packaging remain pending build-51 CI; no real chapter content or source-specific production parser is included.

## Locale and Kotlin runtime compatibility (build 52)

Version 0.25.5 targets the completed build-51 audit's next three shared gaps: missing Locale constants (16 packages), Random.Default.nextBytes(Int) (11) and KMappedMarker (7). These are 34 distinct packages, not 34 newly working readers.

Supply rooted standard Locale constants, constructor language/country/variant identity, equality and getters. DateTimeFormatter ofPattern/toFormatter/withLocale retain Locale references alongside defaults, case options and zones through copies and GC. Compiled-in chrono/pure-rust-locales tables provide month and weekday text; French dotted abbreviations and accented case matching have regressions. Unknown textual locales fail explicitly while supported numeric patterns still work. This does not implement all Java Locale/BCP47 behavior, locale-sensitive casing, calendar extensions, resolver styles or complete CLDR date patterns. Existing pre-1970 LocalDate and millisecond limits remain.

Kotlin collection markers are actual interfaces with their mutable-parent relationships; Java collections are not falsely marked Kotlin read-only. Default-generator byte arrays use bounded host entropy, preserve array identity and requested subranges, and honor the default-argument mask. Negative sizes, invalid ranges and VM limits retain errors. Seeded random conformance is not expanded.

Complete real-APK replays additionally require correct Kotlin hex default masks, Function5 resolution for the APK's own lambda, boxed Float values, virtual Map.getValue with present-null handling, scalar Boolean decoding, static URL form-encoding arguments and the canonical UTF-8 charset spelling. Kotlin Instant addition preserves the existing host's whole-millisecond Duration representation and saturating millisecond boundary. It is not full Kotlin Duration/Instant precision or range support. No source-specific request builder or decoder is added to production.

| Extension | Exact-version owned-fixture evidence, source 0 |
| --- | --- |
| FuryoSquad 1.6.0 | Popular, details, accented French leap-day/August chapter dates, ordered pages, image transport |
| MangaFox.fun 1.6.38 (MangaHub) | Popular with random hex request key, details, dated fractional chapter, plaintext JSON page metadata, ordered pages, image transport |
| Assorted Scans 1.6.0 (MangAdventure) | Popular delegated iterable, nullable Boolean DTO, details, dated fractional chapter, ordered pages, image transport |

All 131 Rust regressions and 10 audit parser/evidence/privacy checks pass locally, along with formatting, warnings-denied Clippy, production-library compilation and generated dependency notices. The selected audit inventories all 34 packages, enumerates 49 sources and executes 357 bounded offline probes, with no unexecuted cells and no observed runtime API gaps in these exercised paths. Complete owned-flow evidence in this subset is limited to the three fixtures; empty-response acceptance is not reader success. Three Swift/C/Rust cases reuse the same neutral owned response files and pinned APKs; native execution awaits hosted Xcode CI. MangaHub's AES-GCM branch, live website availability and cookie persistence from guest CookieJar.saveFromResponse remain unverified or incomplete. Test-only APKs/content are absent from the production bundle. See [BUILD_STATUS.md](../../BUILD_STATUS.md) for hosted build results.

## Searchable matrix and shared HTTP compatibility (build 53)

Version 0.25.6 adds a [per-source compatibility matrix](../../docs/manga-compatibility/README.md), generated from the same actual-runtime audit. HTML works offline, with search, language/status filters, named-test/checksum details, stage columns, a shared-dependency inventory, a ranked API backlog and CSV export. The workflow verifies browser interactions and publishes HTML/CSV/JSON/Markdown with its actual host inventory. Source names come from the frozen public catalog; guest metadata retains only bounded IDs and languages. Runtime errors never expose guest exception strings, request URLs, credentials or cookies in the report.

Complete owned-flow evidence requires all five exact APK/source stages. Partial fixtures, generic empty-response probes, browser harness requirements, missing APIs and unexecuted cells remain distinct. Dependency reference counts are not conformance results. Package updates do not inherit old proof, and package-load failures do not fabricate source indices. "Verified offline" does not verify live sites or every optional branch.

The build-52 full audit's next HTTP gaps affect five multipart packages and four Headers-companion packages. Multipart builders now retain ordered, GC-traced parts and immutable snapshots; string/binary parts, optional filenames, body-derived content headers and matching boundaries cross both HTTP bridges as raw bytes. Custom RequestBody serializers run lazily and retain errors/unknown lengths; bounded output, invalid parts and depth/budget failures have host regressions. Regular form bodies work as nested parts. No file-backed upload or unrestricted streaming support is added.

Root Headers.Companion, preserve ordered duplicate headers and validate vararg/map factory input. Jsoup evaluator Class/Id constructors previously stored bare values that the pinned consumer mistook for tag selectors; canonical escaped literal selectors preserve receiver scope and ordering. Supply the existing Swift HTTP user agent as a virtual `http.agent` property on every command; older/offline callers use `AnimeCompanion/MangaRuntime`. Other virtual properties keep their old behavior and guest environment access remains denied.

| Exact published APK, source 0 | New complete owned flow |
| --- | --- |
| Digital Comic Museum 1.6.0 | Popular catalog, raw UTF-8 multipart search, details, chapter, ordered lazy page URLs, image resolution and transport |
| Rawkuma 1.6.41 (NatsuId) | Nonce request, multipart catalog, generated JSON DTOs, title metadata, dated chapters, ordered pages and image transport |
| Manhuawu 1.6.0 (MCCMS) | Headers factory, evaluator-based catalog/details, chapter order, pages, source-owned image request and transport |

All 139 Rust regressions and 16 audit parser/evidence/privacy checks pass locally; warnings-denied Clippy, formatting, production-library and license-notice generation also pass. Real Chromium tests cover matrix filters, identities, evidence dialogs, CSV, pagination, API-backlog navigation, phone layout and absence of HTTP requests. The nine-package HTTP audit runs 68 probes with no observed API gaps and four unexecuted cells. The committed catalog-wide matrix has complete static inventories for all 1,444 APKs and 14 complete owned flows; its 11,342 operation probes leave 3,887 known cells unexecuted and 271 packages unprobed. Limits remain visible rather than becoming unsupported/verified claims. Three native Swift/C/Rust tests reuse these neutral fixtures; the multipart case additionally checks the C callback's raw bytes in Swift. Native execution awaits hosted Xcode CI. [BUILD_STATUS.md](../../BUILD_STATUS.md) records snapshot coverage and hosted results.

## Build and verification

Build 54 continues the catalog audit with source-framework and preference contracts. UnmeteredSource resolves as a Source marker without changing host network/execution limits. UpdateStrategy constants have stable enum identity and declaration order. Dns.SYSTEM is the default resolver token; Swift retains DNS and HTTPS transport ownership.

SharedPreferences.getAll returns bounded, typed snapshots, including the runtime's lossless string sets. Preference title getters retain the source's schema. Generated Keiyoushi default-URL tracking no longer discards a custom URL explicitly saved in the native settings screen during each fresh command. Other guest migrations remain intact; arbitrary source-written state is still not persisted across commands.

The exact LANraragi 1.6.1, Mango 1.6.0 and StashApp 1.6.0 APKs now have complete owned catalog/details/dated chapters/ordered pages/image-transport fixtures. They use a configured public HTTPS server, not local/private HTTP. Mango's own login form and session-cookie interceptor run again in fresh command VMs. StashApp's generated GraphQL DTOs use corrected simple/annotated enum factories and encoder dispatch; invalid enum values and indexes remain errors. Native Swift/C/Rust cases reuse the same fixtures.

Kotlin monotonic readings use a steady clock and the pinned runtime's millisecond Duration ABI; cancellation exceptions are catchable Java exceptions. This does not establish full Kotlin Duration precision or complete PAM browser readers. Komga's coroutine-context construction, JinmanTiantang's typed-array settings, other browser/TLS/crypto/serialization gaps and live availability remain unverified or unsupported as recorded by the audit.

```bash
# macOS/Xcode: device arm64 plus universal arm64/x86_64 simulator XCFramework
bash scripts/build-manga-runtime.sh
# Fetch integrity-pinned APKs into ignored test storage, then run offline tests
bash scripts/test-manga-runtime.sh
swift test -j 2
xcodegen generate
```

CI builds the XCFramework once and shares it, test-only APK fixtures and license notices with native build/test jobs. The layout checks and dedicated reader checks run `MangaRuntimeTests` on both iPhone and iPad simulators, exercising the actual Swift/C/Rust bridge and a 1.6 catalog. Reader checks also verify long-strip decoding, cache isolation, invalid-image retry, covers, relaunch/resume, chapter switching and settings. The reader's UI fixtures use owned geometric artwork generated only in Debug builds. Test APKs are resources of the test bundle only. Third-party license notices are generated from Cargo's resolved dependency metadata and displayed in About → Runtime licenses.

`support/serialization-decoder.dex` contains unmodified Apache-2.0 classes from JetBrains' kotlinx.serialization 1.9.0 (AbstractDecoder, AbstractEncoder, serialization kinds and protobuf annotations), filling missing host types. It does not contain website-specific logic. Rebuild with `python3 scripts/rebuild-manga-support.py` (Java 17); both input artifacts and resulting bytecode are hash-pinned. Standard Kotlin progression iteration and Java functional/map APIs are implemented in the host bridge; unsupported abstract calls fail explicitly.


## Shared Java/Kotlin continuation (build 55)

Version 0.25.8. Preserve `const/high16` and `const-wide/high16` values already expanded by the DEX decoder. The old interpreter shifted them twice, erasing large integer masks and floating-point bit patterns. Direct instruction regressions cover signed values and typical float/double constants; Komga's generated model with more than sixteen required fields exercises the original failure. The generated interpreter and exact known build-54 cache migration remain checksum-verified.

Coroutine contexts retain keyed elements, replace duplicate keys from the right, preserve jobs and dispatcher identity, and support lookup/removal/folding. Scopes retain their context; nested inline tasks restore the previous context on errors. Parent cancellation rejects new work, task exceptions remain catchable, `awaitAll` retains failures, and VM limits remain fatal. This is the app's bounded, single-guest-thread execution model, not a parallel scheduler or complete kotlinx.coroutines implementation.

Kotlin array concatenation, Java reference-array copies/ranges, `CollectionToArray` and spread arrays preserve component types, dimensions, padding and array-store errors. Generated LinkedHashSet serializers decode bounded JSON arrays into actual ordered sets with Java equality. Reflection adds bounded `Array.newInstance`/`getLength` and real field type/modifier metadata. LocalDate adds validated ISO rendering/construction, signed epoch days, day/month/year arithmetic and leap-day clamping; pre-1970 dates also retain formatter, weekday and zone behavior. Calendar range is bounded by the compiled chrono calendar; existing millisecond Instant/Duration precision and general formatter limitations remain.

Komga 1.6.74's three source instances enumerate and source 0 completes owned catalog, asynchronous details/chapters, pre-epoch and leap-day dates, ordered pages, converted-image URLs and image transport. Its settings exercise the APK's own Apache text library, requiring Java's combining-diacritical-marks Unicode block regex and reflective array length. Its actual Authenticator runs bounded 401 follow-ups with source-provided credentials; static Basic-auth arguments/default charset handling no longer shift their inputs. Both accepted and rejected credentials are covered.

JinmanTiantang 1.6.59's seven mirror choices now load, and owned catalog/details/dated chapters/pages plus an unscrambled image execute. **Modern scrambled images remain partial:** a separate exact-APK regression confirms missing `okio.BufferedSource.peek()` before later image processing. No evidence for those images is added to the complete-flow matrix. Login/check-in/browser paths, arbitrary source-written state and live availability are not established. Native Swift/C/Rust cases reuse the same owned fixtures; production bundles neither APKs nor source content.


## Shared image and stream continuation (build 56)

Version 0.25.9. `okio_peek_compat` provides non-consuming, independently buffered
peek views of the host's eager sources. Views retain their upstream through GC,
observe appends, retain prefetched bytes, reject later refills after upstream
consumption, and close independently. The implemented read/request/EOF paths
retain byte, cache, nesting and work bounds; this is not a general lazy Okio
transport implementation.

`graphics_compat` replaces dimension-only/placeholder behavior on the exercised
bitmap path. PNG, JPEG, WebP and GIF decode into actual ARGB pixels. Static
stream/byte-array argument positions and array offsets/counts are respected.
JPEG quality and PNG output use real encoders and virtual OutputStream writes.
Rectangle copies clip to the destination, validate source bounds and account
for pixel work; pixel arrays support checked positive and negative strides.
Recycling releases storage. Canonical Config/CompressFormat constants are
GC-rooted enum values.

Image buffers are limited to 16,000,000 bytes, individual bitmaps to 16,000,000
pixels, live bitmap storage to 32,000,000 pixels and live peek caches to
32,000,000 bytes. Decoder allocation limits apply in addition to dimension and
pixel checks. Gzip validates trailers/CRC and bounds expansion through virtual
InputStream reads. Closed gzip streams reject reads, while EOF and zero-length
reads retain their standard behavior.

Only ARGB_8888 storage (including Android's ARGB_4444 promotion), default decode
options, untransformed rectangle copies with default paint, and JPEG/PNG
encoding are implemented here. Other configuration/options/paint paths fail
explicitly; unsupported output formats return false. They never emit raw pixel
placeholders as encoded images. This is not full Android graphics support.

Owned band images and an animated GIF exercise the pinned JinmanTiantang APK's
own interceptor. Its DEX bytecode performs row-count hashing, strip selection,
reordering and compression. Production has no Jinman-specific decoder. The
build-55 `peek()` blocker above is historical; build-56 results are recorded in
BUILD_STATUS.md and its focused compatibility matrix. Native and live-site
verification are separate from the offline Rust evidence.

## Shared JVM continuation (build 57)

Version 0.25.10. `continuation_compat` implements stable, VM-rooted suspension tokens,
SafeContinuation state transitions and bounded guest resume chains. Child task
contexts/results are traced by the arena. Lazy tasks start once on start/await;
cancellation, guest failure, instruction exhaustion and timeout remain distinct.
Delays consume real time in short cancellable slices. The runtime uses one guest
thread. It does not provide a general parallel scheduler or pretend that an
unavailable external callback completed.

`method_reflection_compat` searches actual VM declarations/inheritance, enforces
method access and argument conversion, dispatches virtual overrides, boxes return
values and wraps guest exceptions while keeping VM limits fatal. It never exposes
host classes. `property_reference_compat` preserves Kotlin bound/unbound receivers,
metadata, generated subclass accessors and mutable cursor state. Dynamic proxy
creation, full Kotlin reflection and other reflective entry points are not covered.

Java Duration uses normalized seconds/nanoseconds, independently of the pinned
Kotlin millisecond Duration ABI. Instant factories/now/parse and duration arithmetic
retain nanoseconds within the existing signed-millisecond epoch range. Kotlin epoch-second factories/defaults and comparison also retain fractional adjustments; Kotlin duration arguments keep their pinned millisecond ABI. Date builders
support optional sections, literals, numeric widths/signs, custom text maps and
variable-width fractions. Week definitions and weekday text use the real calendar;
generic zoned day/week/month/year arithmetic preserves local time and zone rules.
Formatter/chapter timestamps remain millisecond based. Unsupported units, patterns,
calendar ranges and numeric overflow report errors.

Published APK replays cover InManga and ArabManhwa from catalog to image, ProComic's
mutable pagination references, Code Arc's bound image-refresh references, and the
four additional date paths. Nullable numeric serializable elements keep their Object
ABI; JsonNames alternatives are applied to a decoder-owned copy of the JSON object.
All network responses are owned fixtures. Live website availability is not implied.

The app-owned `test-support/SharedJvmProbe.kt` is also compiled to a test-only DEX.
Its tests actually suspend/resume guest bytecode across GC and exercise Java method
reflection. Rebuild it with JDK 17 using `python3 scripts/rebuild-manga-probe.py`;
the compiler, D8 and output checksums are pinned. The probe is not bundled into the app.

## Shared Kotlin collections and lazy sequences (build 58)

Version 0.25.11. `kotlin_collection_compat` adds the observed reference-array
helpers, backing-map default wrappers and actual Kotlin deque list operations.
Default providers are evaluated only for absent keys through getValue; ordinary
get/contains/iteration do not synthesize entries. Wrappers retain their backing
map and provider as arena-traced references. Java List equality/hash iteration
uses guest methods and preserves callback failures.

`kotlin_text_compat` preserves UTF-16 code units, bounded character-range
iterators (including U+FFFF), and dispatch to the supplied Random instance.
`sequence_compat` supplies lazy line splitting and iterator-based map/filter,
first/find and list consumption, including CRLF/trailing-empty handling, repeated
iteration and mutations before iteration. New native work is bounded by element,
instruction, depth and operation-deadline limits. Older native consumers materialize
these sequences through bounded virtual iteration, retaining their prior eager
behavior; this is not universal lazy sequence support. Unsupported APIs remain gaps.

The pinned DEX decoder combines modified UTF-8 surrogate pairs instead of
corrupting supplementary characters. It rejects malformed encodings. The host
still uses Rust strings, so complete unpaired-surrogate String behavior is not
provided. The reviewed patch, generated-source hashes and exact cache migration
are checked by prepare-manga-interpreter.py.

Nine additional exact APKs exercise the original observed blockers. WaManga and
HentaiHere have neutral owned reading replays, Webcomics has a latest-catalog
replay and Comicabc has catalog/details/chapter evidence. Comicabc's JavaScript
array results remain a separate reader gap. These results do not certify live
websites or all extension versions. Two new native bridge tests share the data.
