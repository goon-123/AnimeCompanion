# Instructions for coding agents (ChatGPT / Codex)

Read `KNOWN_BUGS.md` for the bugs the user has reported that are still open.

Read `HANDOFF-CHATGPT.md` before changing anything. It covers:

- the work loop (catalog check export → fix AniNext's side → IPA → phone checklist);
- how to reproduce an extension failure offline;
- the release steps;
- the open work.

The essentials:

- Start new work from the latest `origin/main` and land it on `main`,
  the one shared branch. The user will say when a separate branch or PR is needed.

- Fix AniNext only. Do not patch Keiyoushi's extensions or work around websites.
- Never bypass Cloudflare, Turnstile or captchas, and never send automated
  requests to manga sites. Reproduce failures with saved or made-up responses.
- Runtime fixes go in `Tools/MangaRuntime/src/*_compat.rs`.
  - Never hand-edit `Tools/MangaRuntime/target/patched-dexvm/`, which is
    generated.
  - Interpreter changes go through `Tools/MangaRuntime/support/dexvm-core.patch`
    and the hashes in `scripts/prepare-manga-interpreter.py`.
- Before pushing, run in `Tools/MangaRuntime`:
  - `cargo fmt`
  - `MANGA_TEST_APK_DIR=$PWD/target/fixtures cargo test -q --release --lib`
  - `cargo clippy -q --locked --all-targets -- -D warnings`
- Swift compiles only in CI: `gh workflow run ios-build.yml --ref <branch> -R goon-123/AnimeCompanion`.
- Changing `docs/releases/release.json` on `main` publishes a public release.
  Do it only when asked.
- Each build:
  - bump `project.yml`, `SafariExtension/Resources/manifest.json` and
    `runtimeSince` in `App/MangaCatalogCheck.swift`;
  - add a section at the top of `BUILD_STATUS.md` and `HANDOFF.md`.
- Keep the user's personal details out of commits and requests.
