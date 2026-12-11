# Embedding the extension runtime in another app

`Tools/MangaRuntime` runs unmodified Mihon/Keiyoushi source extensions (the
APKs as published) on any platform Rust targets, with no Android runtime. The
host app supplies networking; the runtime does everything else. This page is
the whole contract: two C functions, a command JSON, an HTTP callback, and the
results.

## Build

```sh
cargo build --release --locked --manifest-path Tools/MangaRuntime/Cargo.toml   # host library
bash scripts/build-manga-runtime.sh     # macOS/Xcode: device + simulator XCFramework
bash scripts/test-manga-runtime.sh      # pinned test APKs, then the offline suite
```

Link the static library (or the XCFramework) and import
`include/AnimeMangaRuntime.h` (`module.modulemap` makes it a Swift/Clang
module named `AnimeMangaRuntime`). Licences of bundled crates are generated
by CI into `App/MangaRuntimeLicenses.txt`; ship that file with your app.

## C API

```c
typedef char *(*ACMangaHTTP)(void *context, const char *request_json);
typedef void (*ACMangaReleaseHTTP)(char *response_json);
char *ac_manga_execute(const uint8_t *apk, size_t apk_length, const char *command_json,
                       ACMangaHTTP http, ACMangaReleaseHTTP release_http, void *context);
void ac_manga_free_string(char *string);
void ac_manga_release_sessions(void);
void ac_manga_release_source(const char *source_id);
```

- Run synchronous calls off the main thread. AniNext allows up to four bulk
  searches against different sources at once and serializes all other operations.
  Calls sharing a source ID or cache directory must run in order.
- `http` is called once per request the extension makes and must block until
  the response is ready: on the calling thread, or for a retained source on the
  runtime's session thread while the call waits. Return a heap string you
  own; the runtime hands it back to `release_http` once read.
- `keepSession: true` keeps the source loaded for the next call with the same
  APK, source, settings and device context (at most three, each released
  after ten idle minutes), as Mihon keeps a source for as long as it runs.
  Extensions keep things in memory between operations, such as a passed site
  check or a signing key; without it they redo that work on every call. A
  source that a runtime limit or a missing API stopped is never reused.
  `ac_manga_release_sessions` drops every kept source at once (memory
  warnings and resets) and returns without waiting.
- `bulkSearch: true` borrows a matching loaded source. A cold bulk search
  uses a temporary VM. The host defers interactive checks until the reader
  opens the source. `ac_manga_release_source` invalidates the specified
  source when its extension or website session changes.
- Free the returned result with `ac_manga_free_string`.
- Each call is limited in instructions, call depth, requests (64), memory and
  time. A call that hits a limit fails cleanly; it never takes the app down.

## Command JSON

| key | type | meaning |
| --- | --- | --- |
| `op` | string | `inspect`, `popular`, `latest`, `search`, `book`, `details`, `chapters`, `pages`, `image` |
| `source` | int | index into the `sources` list from `inspect` (multi-language APKs hold several) |
| `page` | int | 1-based page for `popular`/`latest`/`search` |
| `query` | string | search text |
| `modern` | bool | `true` for the current result shapes below (use it) |
| `timeZoneID` | string | IANA zone the extension's date parsing should use |
| `httpUserAgent` | string | default `User-Agent` for `headersBuilder()` |
| `manga` | object | `{url, title, author, artist, description, genre, status, thumbnailURL, memo}` as returned by a listing; only `url` is required |
| `chapter` | object | `{url, name, uploadedAt, scanlator, chapterNumber, memo}` from `book`/`chapters` |
| `image` | object | `{index, url, imageURL}` from `pages` |
| `settingsSourceID` | string | the source `id`; required when passing `settings` |
| `settings` | object | the extension's SharedPreferences values: string, bool, int, long, float or string-array |
| `keepSession` | bool | keep this source loaded for later calls (see above); for screens someone is using, not for bulk checks |
| `bulkSearch` | bool | search using a matching warm session if available |
| `cacheDirectory` | string | an absolute folder you keep for this source; `Context.getCacheDir()` points there, file access is allowed only inside it, and it is trimmed to 64 MB after each call |

## Results

Every call returns `{"ok":true,"data":…}` or
`{"ok":false,"error":"message","diagnostic":{…}}`. The diagnostic classifies
the failure (network, website verification, source response, missing runtime
API) so you can show the right action.

- `inspect` → `{packageName, versionName, sources:[{index, id, name, language, homeURL, supportsLatest}]}`
- `popular` / `latest` / `search` → `{mangas:[manga], hasNext}`
- `book` → the manga with details plus `chapters:[chapter]` (one call for a series page)
- `details` → manga; `chapters` → `[chapter]`
- `pages` → `[{index, url, imageURL}]`
- `image` → `{bodyBase64}`: the image after the extension's interceptors
  (descrambling, decryption). GIF, WebP, APNG and HEIC pass through intact,
  so animated covers and pages keep every frame.

`id` is the extension's 64-bit source id as a string; use it as the stable key
for libraries, settings and caches. `memo` values are opaque: store them and
pass them back.

## HTTP callback

Request (from the runtime):

```json
{"url":"https://…","method":"GET","headers":[["Referer","https://…"]],
 "body":"text body or null","bodyBase64":"binary body or null"}
```

Response (from the host):

```json
{"code":200,"url":"https://final/after/redirects","headers":[["Content-Type","text/html"]],
 "bodyBase64":"…"}
```

Follow redirects yourself and report where they ended in `url`. Keep a cookie
store per site; send the extension's headers as given. Codes of 599 mean "no
response". Do not solve Cloudflare or captcha pages automatically: show the
page in a web view, let the person pass it, then retry with that web view's
cookies and user agent.

## Keeping sources up to date

Extensions come from a Mihon repository such as Keiyoushi. A repository
publishes `index.min.json` (each entry has `pkg`, `apk`, `version`, `code`,
`lang`, `nsfw` and `sources`) and the APKs under `apk/`. To update:

1. Fetch the index at launch (this app checks at most every 30 minutes).
2. Compare each installed package's `code` with the index; a higher code is an
   update.
3. Download the new APK, run `inspect` on it to validate it, then replace the
   stored file. Keep source ids, settings and the cache folder.

No runtime change is needed when the repository owner publishes a new
version: the runtime executes the new bytecode as it is.

## Swift example

```swift
import AnimeMangaRuntime

func run(apk: Data, command: [String: Any]) throws -> Any {
    let json = String(data: try JSONSerialization.data(withJSONObject: command), encoding: .utf8)!
    let http: ACMangaHTTP = { _, request in
        // Decode `request`, perform it synchronously (e.g. a semaphore around URLSession),
        // then return strdup(responseJSON).
        strdup(#"{"code":599,"headers":[],"bodyBase64":""}"#)
    }
    let release: ACMangaReleaseHTTP = { free($0) }
    let result = apk.withUnsafeBytes { bytes in
        ac_manga_execute(bytes.bindMemory(to: UInt8.self).baseAddress, apk.count, json, http, release, nil)
    }
    defer { ac_manga_free_string(result) }
    return try JSONSerialization.jsonObject(with: Data(String(cString: result!).utf8))
}
```

`App/MangaRuntime.swift` is this app's full host: cookies, redirect
reporting, settings, per-source cache folders and cancellation.

## Licence

The runtime's own code follows this repository's licence.
`support/serialization-decoder.dex` holds unmodified Apache-2.0 classes from
JetBrains' kotlinx.serialization 1.9.0, rebuilt reproducibly by
`scripts/rebuild-manga-support.py`. Extensions are the property of their
authors; this runtime does not include, change or redistribute any of them.
