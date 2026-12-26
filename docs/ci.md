# How builds and tests run

One workflow, `ios-build.yml`. Everything is compiled once per run and shared.

- `Build on-device manga runtime` compiles the Rust libraries, or takes them
  from the cache when nothing that goes into them changed.
- `build` compiles the IPA from them and uploads it straight away. The other
  checks run beside it and still fail the run.
- `Build simulator tests` compiles the app and all its tests once (manual runs
  only). The Swift runtime suite and every UI test job download the result and
  start testing. That is a Debug simulator build, so it can't be the IPA.

GitHub runs at most five Mac jobs at once for this account, over all runs.
So use one run for the IPA and its tests, on the branch being worked on:

```sh
gh workflow run ios-build.yml --ref <branch> -R goon-123/AnimeCompanion \
  -f ui_tests="WebtoonReaderUITests SaveSeriesUITests/testATitleWithoutAStatusSaysUnknown"
```

- `ui_tests`: classes, or `Class/test`. `scripts/ui-test-plan.py` splits them
  evenly over `ui_shards` Macs per device (2 by default) and stops on a name
  that doesn't exist.
- `ui_devices`: `iphone ipad` (default), `iphone` or `ipad`.
- `mac`: `macos-15-intel` (default) or `macos-15` (Apple silicon). On
  23 December 2026 GitHub reported a shortage of arm64 Macs, and jobs waited
  half an hour and were then dropped. Look at a waiting job's annotations
  before blaming the workflow. The compiled tests only run on the same kind.
- `make_ipa=false` when only tests changed. It runs beside an IPA run on the
  same branch instead of cancelling it.
- `run_ui_tests=true` with no `ui_tests` runs every suite.
- `show_screens=true` prints every picture the UI tests keep into the job's log,
  small. `DesignTourUITests` opens every page with made-up titles for this:
  `scripts/read-screens.py job.log <folder>` turns the log back into pictures.
- `simulator`: another iPhone simulator, such as `iOS-26 iPhone 17 Pro Max`.
  The first iPhone with iOS 18 is the default, and also the fallback.

Xcode's own video of every UI test is turned off (`scripts/no-test-recording.py`):
encoding it used up to two of the Mac's processors. Tests keep their own pictures.

Throwaway branches for picking tests are no longer needed, and are slower:
a branch can only use caches from itself and from `main`.

XcodeGen is pinned in `scripts/generate-xcode-project.sh`. Don't install it with
Homebrew in CI: that compiles it from source on some runners.
