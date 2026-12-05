# English catalog report from AniNext 0.62.17 (172)

The phone export counts one row per source and language. A read means Popular, series details, chapter pages and the first page image succeeded for one chapter.

| Outcome | Build 171 | Exported on build 172 | Change |
|---|---:|---:|---:|
| Read | 285 | 377 | +92 |
| AniNext failure | 63 | 83 | +20 |
| Website failure | 222 | 48 | −174 |
| Source failure | 109 | 150 | +41 |
| Connection failure | 0 | 0 | 0 |
| Needs website verification | 36 | 57 | +21 |
| Total | 715 | 715 | 0 |

The share of rows that read rose from 39.9% to 52.7%. Zero failures in this export occurred during package download and inspection. That agrees with the release-cache improvement. The comparison uses the previous totals supplied with this export.

## Which build actually ran the checks?

Build 172 saved the extension version and the check date. It skipped completed entries when the extension version matched, including after an AniNext update, and wrote the currently installed build in the export header. An old result and a fresh result from the same day look identical. Ahri Gallery and DLsite even carry error classifications that build 172 explicitly changed. The export cannot establish which individual checks ran under 172.

Build 173 records the app build in the catalog history. An update starts a fresh catalog check. Stopping and continuing within one build retains progress. Installed extensions and the reading library use separate storage.

## All 83 AniNext failure rows

English is the default in this table. A source with both English and all-language entries is counted twice in the export.

| Reported API or failure | Rows | Affected sources | Fix or next evidence needed |
|---|---:|---|---|
| `java.math.RoundingMode` | 29 | Atsumaru, Chikari, ClanManhwa, Comico.moe, Comizy, Diva Scans, Drake Scans, Elf Toon, HariManga.co.uk, Hentai18, Inkora, Kayn Scans, Kun Manga Online, KunManga.co.uk, Lector Hentai, Manga Ball, MangaDot, MangaFire, Mangago, MangaHot, MangaK, Mangastash, Manhwa18Dash, ManhwaFan, ManhwaH, Monochrome Scans, NovelDex, Plumics, ReiManga | Build 172 added Java rounding. The exact Manga Ball APK already has an owned rating test. Retest series details on a fresh build before changing rounding. |
| Runtime gap without a method name | 17 | Danke fürs Lesen, DC Universe Infinite, Guya, Hachirumi, Infinite-Scan, Kemono (all), KillSixBillionDemons, Leslie&Victims, MadaraDex, Magical Translators, Mangack, Pixiv, Tidal Scans, Valir Scans, XCOMIC (all), XCOMIC (en), XOXO Comics | Repeat with build-tagged checks. Guya, Danke fürs Lesen, Hachirumi and Magical Translators have boxed-number fixes. Pixiv has a null-vararg fix. Kemono has a sorting fix. Use the first fresh diagnostic and an owned response for the remaining names. |
| Execution limit | 5 | Dream-Manga, InfinityScans, Lunar Manga (all), Lunar Manga (en), Tailspace | Dream-Manga and InfinityScans have a WebView wait fix in 172. Lunar Manga needs document-start scripts and a WebView message channel. Profile Tailspace against owned data before changing the shared instruction budget. |
| `org.jsoup.nodes.Element.siblingIndex` | 4 | LewdManhwa, Toonx, Toonz, Webnex | Build 173 implements sibling positions and same-document child insertion. Toonz uses both for streamed HTML. Recheck the other APKs at their reported stages. |
| Response size limit | 3 | Coomer (all), Pawchive (all), Top Manhua | Check compressed and decoded sizes against the 16 MB cap and peak memory on a phone. Coomer lists creators. Pawchive fails on Popular and Top Manhua on details. The report gives no byte counts. |
| `kotlin.text.MatcherMatchResult` | 3 | Manga Omega, MangaLix, Uncensored Manga | MatchResult.range support landed in 172. Check whether Popular reaches a different regex method. |
| `kotlin.collections.CollectionsKt` | 2 | DouDouDoujin (all), Mangamo | Resolve the actual method for each APK on a fresh check. The class name alone covers many unrelated methods. |
| `kotlin.collections.IndexedValue` | 2 | Luscious (all), Luscious (en) | IndexedValue support landed in 172. Retry Luscious pages once per listed language. |
| `kotlin.time.Instant$Companion` | 2 | MangaDex (all), MangaDex (en) | Build 172 added fromEpochMilliseconds. Recheck the first MangaDex image in each language entry. |
| `kotlin.reflect.KFunction` | 2 | ToonLook (all), ToonLook (en) | Trace the callable reference used by the image operation. Implement and test the required reflection contract. |
| `kotlin.coroutines.jvm.internal.CoroutineStackFrame` | 2 | VIZ Manga, VIZ Shonen Jump | The VIZ APK references getCallerFrame and getStackTraceElement. Reproduce the continuation chain and implement its frame semantics. |
| `kotlinx.serialization.internal.LinkedHashSetSerializer` | 1 | Clown Corps | Set decoding landed in 172. Retry Clown Corps details with the current runtime. |
| `kotlin.text.UStringsKt` | 1 | Coffee Manga (Unoriginal) (en) | Unsigned parsing landed in 172. Retry pages and capture the precise overload if it recurs. |
| `okio.CipherSource` | 1 | Coolmic | Cipher source reads landed in 172. Retry the first image. |
| `java.lang.Long` | 1 | Doro Toons | Long bit helpers landed in 172. Retry Popular and identify any remaining signature. |
| `kotlinx.coroutines.sync.SemaphoreKt` | 1 | Everia.club (all) | Semaphore support landed in 172. Retry the chapter that exercises parallel page reads. |
| `java.time.temporal.TemporalQuery` | 1 | Kemono Café | Build 172 added the date formatter query path. Recheck Kemono Café details. |
| `java.util.zip.GZIPOutputStream` | 1 | Kotokotek | GZIP output landed in 172. Retry Kotokotek pages. |
| `kotlin.collections.Grouping` | 1 | Pepper&Carrot (all) | Build 172 added eachCount. Pepper&Carrot also needs protobuf encoding. Recheck which operation stops first. |
| `org.jsoup.nodes.Element.before` | 1 | PornhwaDB Reader | APK references before(Node) returning Element. Add ordered insertion with correct node identity and adoption, then exercise its Popular parser. |
| `kotlin.time.Duration.times` | 1 | Rule34Comic | Disassemble the exact mangled overload and test duration multiplication, including saturation and infinities. |
| `kotlinx.serialization.internal.InstantSerializer` | 1 | Schale Scans | Trace the wire type and add the matching Instant serializer with a round-trip fixture. |
| `android.text.Html.escapeHtml` | 1 | The Draw Play | Build 173 implements Android caption escaping. Recheck chapter pages containing hover text. |

## Suspects among the 150 source failures

| Sources | What the report says | Why to investigate |
|---|---|---|
| Ahri Gallery (all, en), DLsite, PandaChaika (all, en) | Jsoup data limit, MS932 charset, unsupported date pattern | These messages originate in the runtime. Build 172 moved these errors to the AniNext category. Ahri and PandaChaika have earlier fixes. DLsite still needs a Windows-31J decoder and a byte fixture. |
| BookWalker, Manga Million, Manga UP! | Required serialized field missing, without a field name | Build 172 added nullable protobuf descriptors and named missing fields. Retry the same stage. A fresh named missing field needs comparison against an owned response with that field present and absent. |
| Comikey, Philia Scans | “not a collection” on pages, AES block alignment on the first image | These match the Headers iteration and AES/CTR cipher-source fixes in 172. Both need fresh results. |
| HNI-Scantrad | Expected a JSON object and descriptor | The runtime emits this message. An unexpected input shape can also trigger it. Compare the actual top-level type and serializer using a small redacted example. |
| emaqi | AES-GCM authentication failure on the first page image | The runtime implements key exchange and authenticated decryption. A mismatched key, tag or associated data can produce the same message. Reproduce using test keys and a known-answer vector. |
| AllManga, The Far Side, Mangahere | WebView wait timed out, invalid date or pattern, JavaScript syntax error | Check browser event delivery, date parsing and the JavaScript engine independently using owned inputs. The export gives only the terminal message. |
| J-Novel, MangaDraft, Hentai.name, NHentai.website | String range, array index and number parsing errors | These are Java-style errors. Check UTF-16 offsets, empty collections and empty numeric fields against equivalent Android inputs. |
| MangaTaro, Rolia Scan, War For Rayuba | ClassCastException | A host boxing or collection-type difference can cause the same exception as invalid source data. The export omits the two types. |
| Commit Strip, TopManhua.fan, Zazamanga, Zinmanga.net | HTTP 301 or 302 in the source category | Check redirect handling and origin classification with an owned redirect chain. |
| Comix, DeviantArt, Erofus | No value present or empty collection | Optional or collection access can legitimately fail on empty input. Capture the stage and an owned example before changing a runtime helper. |
| 35 null-pointer rows, 25 empty Popular rows, nine chapterless samples | Multiple sources return the same broad symptoms | Weak evidence individually. The null-pointer cluster includes five “Read … Online” sources. Compare a shared parser on the same HTML in Mihon before attributing these rows to AniNext. |
| Temple Scan | Requests Android WebView for website verification | Reader verification stays manual. This row does not identify a missing runtime method. |

## Status of the changes shipped in 172

- The package-download improvement has device evidence. The throttling cluster disappeared from the export.
- **Repeated symptoms.** RoundingMode, Instant.fromEpochMilliseconds, MatchResult.range, GZIPOutputStream, unsigned string and Long helpers, IndexedValue, Semaphore, the TemporalQuery path, Grouping.eachCount and the Set serializer all have matching class or family names in the export. Only a fresh run or method-level replay can establish which individual fix is still needed.
- **Repeated at the same stages.** Dream-Manga and InfinityScans stop at their execution limit. Guya, Danke fürs Lesen, Hachirumi and Magical Translators stop at details. Pixiv stops at details and Kemono at Popular. The older browser-wait, map-boxing, null-vararg and sorting fixes remain in the runtime. Kemono can still exceed the instruction budget on a sufficiently large list.
- **Repeated messages.** Ahri Gallery reports the Jsoup inline-script limit. Coolmic names CipherSource. BookWalker, Manga Million and Manga UP! report an unnamed required field. Comikey reports collection iteration and Philia Scans reports AES alignment. PandaChaika reports the date pattern. These are priority retests for the script, read, protobuf, Headers, CTR and zone-name changes.
- **No independent device verdict.** CoroutineScope.cancel(message), YearMonth, LocalDate comparisons, TimeMark.hasPassedNow, LruCache and OkHttp removePathSegment have no unambiguous method-specific outcome here. The same applies to the exact zone pattern and to the named-field diagnostic on a fresh failure.
- **Limits and classification.** Three rows were labeled as size limits and five as execution limits. Some runtime-origin strings still appear under Source side in the export. Build-specific history makes the next classification check interpretable.

## Short phone check for build 173

1. Open **Extensions → Check the catalog → English**. On the first launch of 173, the number left should equal the number in scope. After checking a few sources, stop and reopen. Continue should retain those new results.
2. In **Manga Ball (English)**, open a rated series, view details and chapters, and open its first page. Report the first failing stage if it stops.
3. Open **Toonz → Popular** and select a series from the list. In **The Draw Play**, open a strip with hover text and check that its image and caption pages are offered.
4. Share the new catalog export. The source name and exact failing step are enough for the next round.
