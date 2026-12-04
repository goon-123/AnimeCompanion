# Pinned extension regression inputs

These unmodified APKs were published by the Tachiyomi/Keiyoushi extension contributors and are retained solely for offline regression tests. They are not included in the Release application.

- Original filenames, distribution URLs, SHA-256 digests and test coverage are recorded in `../../support/compatibility-fixtures.json`.
- Upstream source and contributor notices: https://github.com/keiyoushi/extensions-source
- Upstream license: Apache License 2.0, included in `LICENSE`.

The historical APKs were recovered from the hash-verified fixtures of this repository's successful runtime build (Actions run 40337296297, artifact 12657586488). Manga Ball 1.6.8 was downloaded from its official Keiyoushi release and verified against the published GitHub asset SHA-256. `scripts/test-manga-runtime.sh` checks all pinned APK digests before running any test. The three classic interpreter fixtures come from its independently verified Git checkout.
