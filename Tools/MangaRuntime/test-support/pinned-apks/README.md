# Pinned extension regression inputs

These unmodified APKs were published by the Tachiyomi/Keiyoushi extension contributors and are retained solely for offline regression tests after historical release URLs stopped resolving. They are not included in the Release application.

- Original filenames, distribution URLs, SHA-256 digests and test coverage are recorded in `../../support/compatibility-fixtures.json`.
- Upstream source and contributor notices: https://github.com/keiyoushi/extensions-source
- Upstream license: Apache License 2.0, included in `LICENSE`.

The bytes were recovered from the hash-verified fixtures of this repository's successful runtime build (Actions run 40337296297, artifact 12657586488). Every file matches its original manifest digest. Manga Ball 1.6.8, MangaFire 1.6.41, MangaKatana 1.6.2, Submanhwa 1.6.5 and Mangakakalot 1.6.32 were downloaded directly from their Keiyoushi release URLs. `scripts/test-manga-runtime.sh` checks all pinned APK digests before running any test. The three classic interpreter fixtures continue to come from its independently verified Git checkout.

1Manga.co 1.6.41 is the December 2026 rebuild (release `2dab490-1`), which reads `SManga.update_strategy` and `UpdateStrategy.values()` through Keiyoushi's regenerated source library. Its digest is checked by `scripts/test-manga-runtime.sh`.

Schale Scans 1.6.1 (release `2dab490-1`) and ToonLook 1.6.2 (release `2dab490-0`) are from the same rebuild. Schale decodes dates with kotlinx's `InstantSerializer`; ToonLook descrambles page images after trying Mihon's and Tachiyomi's native decoders. Their digests are checked by `scripts/test-manga-runtime.sh`.

MangaCloud 1.6.2 (release `0793b1b`) was downloaded directly from its Keiyoushi release URL. It runs a Turnstile check once, remembers that it has done so in memory, and only checks again when the site answers 409. The kept-session regression test uses it to prove that AniNext no longer forgets that between screens. Its digest is checked by `scripts/test-manga-runtime.sh`.
