#!/usr/bin/env bash
set -euo pipefail

device_family="${1:-iphone}"
if [[ "$device_family" != iphone && "$device_family" != ipad ]]; then
  echo "Expected iphone or ipad"
  exit 2
fi
result_path="build/SimulatorTests.xcresult"
screenshot_path="build/screenshots"
test_class="AppSmokeTests"
test_scope="${2:-full}"
if [[ "$test_scope" != full && "$test_scope" != focused && "$test_scope" != weekly && "$test_scope" != schedule && "$test_scope" != presentation && "$test_scope" != fixes && "$test_scope" != streams && "$test_scope" != layout && "$test_scope" != reader && "$test_scope" != visuals && "$test_scope" != customization && "$test_scope" != news && "$test_scope" != explore && "$test_scope" != explore-fixes && "$test_scope" != dock-gallery && "$test_scope" != downloads && "$test_scope" != runtime && "$test_scope" != custom ]]; then
  echo "Expected full, focused, weekly, schedule, presentation, fixes, streams, layout, reader, runtime, visuals, customization, news, explore, explore-fixes, dock-gallery or custom test scope"
  exit 2
fi
if [[ "$device_family" == ipad ]]; then
  result_path="build/IPadTests.xcresult"
  screenshot_path="build/ipad-screenshots"
  test_class="IPadLayoutTests"
fi
if [[ "$test_scope" == focused ]]; then
  result_path="build/Focused-${device_family}.xcresult"
  screenshot_path="build/focused-${device_family}-screenshots"
fi
if [[ "$test_scope" == weekly || "$test_scope" == schedule || "$test_scope" == presentation ]]; then
  result_path="build/Weekly-${device_family}.xcresult"
  screenshot_path="build/weekly-${device_family}-screenshots"
fi
if [[ "$test_scope" == fixes || "$test_scope" == streams || "$test_scope" == layout ]]; then
  result_path="build/Fixes-${device_family}.xcresult"
  screenshot_path="build/fixes-${device_family}-screenshots"
fi
diagnostic_path="build/fixes-${device_family}-diagnostics"
if [[ "$test_scope" == visuals ]]; then
  result_path="build/Visuals-${device_family}.xcresult"
  screenshot_path="build/visuals-${device_family}-screenshots"
  diagnostic_path="build/visuals-${device_family}-diagnostics"
fi
if [[ "$test_scope" == reader ]]; then
  result_path="build/Reader-${device_family}.xcresult"
  screenshot_path="build/reader-${device_family}-screenshots"
  diagnostic_path="build/reader-${device_family}-diagnostics"
fi
if [[ "$test_scope" == runtime ]]; then
  result_path="build/Runtime-${device_family}.xcresult"
  screenshot_path="build/runtime-${device_family}-screenshots"
  diagnostic_path="build/runtime-${device_family}-diagnostics"
  # A stuck test fails with its name instead of using up the job.
  test_retry_arguments=(-test-timeouts-enabled YES -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 600)
fi

if [[ "$test_scope" == customization ]]; then
  result_path="build/Customization-${device_family}.xcresult"
  screenshot_path="build/customization-${device_family}-screenshots"
  diagnostic_path="build/customization-${device_family}-diagnostics"
fi

if [[ "$test_scope" == news ]]; then
  result_path="build/News-${device_family}.xcresult"
  screenshot_path="build/news-${device_family}-screenshots"
  diagnostic_path="build/news-${device_family}-diagnostics"
fi

if [[ "$test_scope" == explore ]]; then
  result_path="build/Explore-${device_family}.xcresult"
  screenshot_path="build/explore-${device_family}-screenshots"
  diagnostic_path="build/explore-${device_family}-diagnostics"
fi

# UI_TESTS names the tests, as Target/Class or Target/Class/test.
if [[ "$test_scope" == custom ]]; then
  result_path="build/Custom-${device_family}.xcresult"
  screenshot_path="build/custom-${device_family}-screenshots"
  diagnostic_path="build/custom-${device_family}-diagnostics"
fi

# Bound the workaround to this disposable test runner and resume paused services.
background_watcher_pid=""
# Preserve reviewable screenshots even when an assertion fails.
export_attachments() {
  if [ -n "$background_watcher_pid" ]; then
    kill -TERM "$background_watcher_pid" 2>/dev/null || true
    wait "$background_watcher_pid" || true
  fi
  if [ -d "$result_path" ]; then
    xcrun xcresulttool export attachments --path "$result_path" \
      --output-path "$screenshot_path" || true
    # Pictures in the log, for a design that should be looked at right away.
    if [[ "${SHOW_SCREENS:-}" == true ]]; then
      python3 scripts/print-screens.py "$screenshot_path" || true
    fi
  fi
}
trap export_attachments EXIT

simulator_id="$(xcrun simctl list devices available --json | python3 -c '
import json,os,sys
devices=json.load(sys.stdin)["devices"]
family=sys.argv[1]
scope=sys.argv[2]
candidates=[(runtime,d) for runtime,items in devices.items() if "iOS-18" in runtime or "iOS-26" in runtime
        for d in items if d.get("isAvailable") and
        (d["name"].startswith("iPhone") if family == "iphone" else
         d["name"].startswith("iPad Pro") and ("11-inch" in d["name"] or "11 inch" in d["name"]))]
if not candidates:
    raise SystemExit("No available " + family + " simulator (iPad must be an 11-inch Pro)")
# The hosted iOS 26 runtime has repeatedly stalled before app launch. Exercise
# the supported iOS 18 runtime when present; builds still use the iOS 26 SDK.
if scope == "dock-gallery":
    candidates=[item for item in candidates if "iOS-26" in item[0]]
    if not candidates: raise SystemExit("The Liquid Glass dock check requires an iOS 26 simulator")
# SIMULATOR asks for one kind, for example "iOS-26 iPhone 17 Pro Max".
wanted=os.environ.get("SIMULATOR", "").split(" ", 1)
if family == "iphone" and wanted[0]:
    candidates=[item for item in candidates if wanted[0] in item[0] and (len(wanted) == 1 or item[1]["name"] == wanted[1])] or candidates
candidates.sort(key=lambda item: (0 if "iOS-18" in item[0] else 1, item[0], item[1]["name"]))
runtime,device=candidates[0]
print("Testing " + device["name"] + " with " + runtime, file=sys.stderr)
print(device["udid"])
' "$device_family" "$test_scope")"

# Bring the iOS 26 device to a ready state before XCTest starts its runner.
# Bound this separately so a stalled simulator reports a clear startup failure.
python3 - "$simulator_id" <<'PY'
import subprocess,sys
try:
    print('Starting simulator and waiting for readiness...',flush=True)
    # An already booted device returns a nonzero code here; bootstatus below
    # remains the authoritative readiness check.
    subprocess.run(['xcrun','simctl','boot',sys.argv[1]],timeout=120)
    # A fresh hosted runner can spend several minutes on first-boot data
    # migration while still making progress; the job's own limit is 60 minutes.
    completed=subprocess.run(['xcrun','simctl','bootstatus',sys.argv[1],'-b'],timeout=600)
    raise SystemExit(completed.returncode)
except subprocess.TimeoutExpired:
    raise SystemExit('Simulator startup timed out; rerun on a fresh runner.')
PY

if [[ "$test_scope" == dock-gallery ]]; then
  xcrun simctl ui "$simulator_id" appearance dark
fi

# iOS 18.5 can omit WebKit's Swift overlay from dyld's default search path
# (WebKit bug 293831). Resolve the library from this exact simulator runtime,
# and expose it only in the disposable simulator build-products directory.
simulator_runtime_root="$(python3 - "$simulator_id" <<'PY'
import json, pathlib, subprocess, sys
devices=json.loads(subprocess.check_output(['xcrun','simctl','list','devices','available','--json']))['devices']
runtime_id=next(key for key,items in devices.items() if any(d['udid']==sys.argv[1] for d in items))
runtimes=json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','--json']))['runtimes']
runtime=next(r for r in runtimes if r['identifier']==runtime_id)
print(pathlib.Path(runtime['bundlePath'])/'Contents/Resources/RuntimeRoot')
PY
)"
simulator_products="build/Simulator/Build/Products/Debug-iphonesimulator"
for simulator_swift_library in \
  "$simulator_runtime_root/System/Cryptexes/OS/usr/lib/swift/libswiftWebKit.dylib" \
  "$simulator_runtime_root/usr/lib/swift/libswiftWebKit.dylib"; do
  if [[ -f "$simulator_swift_library" ]]; then
    mkdir -p "$simulator_products"
    ln -sf "$simulator_swift_library" "$simulator_products/libswiftWebKit.dylib"
    echo "Using the selected simulator runtime's WebKit Swift library."
    break
  fi
done

# Leave simulator services running normally. Suspending system services can
# interfere with browser navigation, account UI, and XCTest app launch.

# Permit one retry for a cold hosted simulator's first-launch timeout.
# Both attempts stay in xcresult; repeated failures still fail the job.
test_arguments=(-only-testing:AnimeCompanionUITests/WeeklyScheduleUITests)
if [[ "$test_scope" != weekly && "$test_scope" != schedule ]]; then
test_arguments=(-only-testing:AnimeCompanionUITests/ImmersivePlaybackTests
  -only-testing:AnimeCompanionUITests/MetadataTrackingUITests
  -only-testing:AnimeCompanionUITests/AiringProgressUITests
  -only-testing:AnimeCompanionUITests/PolishedDesignUITests
  -only-testing:AnimeCompanionUITests/WeeklyScheduleUITests
  -only-testing:AnimeCompanionUITests/ExplorePresentationUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/PhaseOneReliabilityUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/SourceAudioUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/PhaseTwoNavigationUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/PhaseThreePerformanceUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/ExploreAndAddonUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/AddonDirectoryUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/StreamPickerUITests)
test_arguments+=(-only-testing:AnimeCompanionUITests/TabletPresentationUITests)
fi
if [[ "$test_scope" == presentation ]]; then
  result_path="build/Presentation-${device_family}.xcresult"
  screenshot_path="build/presentation-${device_family}-screenshots"
  test_arguments=(-only-testing:AnimeCompanionUITests/AgendaPosterPresentationUITests)
fi
if [[ "$test_scope" == schedule ]]; then
  test_arguments+=(
    -only-testing:AnimeCompanionUITests/LibraryPresentationUITests
    -only-testing:AnimeCompanionUITests/LibraryDetailImprovementsUITests
    -only-testing:AnimeCompanionUITests/LibraryScheduleRedesignUITests
    -only-testing:AnimeCompanionUITests/AiringProgressUITests
  )
fi
if [[ "$test_scope" == full ]]; then
  test_arguments+=("-only-testing:AnimeCompanionUITests/$test_class"
    -only-testing:AnimeCompanionUITests/DiscoveryNavigationTests
    -only-testing:AnimeCompanionUITests/ExploreUpgradeTests
    -only-testing:AnimeCompanionUITests/PlaybackUITests)
fi
if [[ "$test_scope" == fixes ]]; then
  test_arguments=(
    -only-testing:AnimeCompanionUITests/ExploreAndAddonUITests/testLargeTwoColumnPostersAutomaticallyLoadMoreAfterScrollingStops
    -only-testing:AnimeCompanionUITests/ExploreAndAddonUITests/testListAutomaticallyLoadsMoreAfterScrollingStops
    -only-testing:AnimeCompanionUITests/PhaseOneReliabilityUITests/testPartialFilteredScanExplainsCoverageAndCanContinueToCatalogEnd
    -only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests/testHTTP400CacheMissExplainsTheCauseAndCanBeRetriedWithUserApproval
    -only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests/testOnDeviceTypeScriptSearchAndExactTorBoxFileHandoff
    -only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests/testWatchCombinesStreamingTorrentSearchAndInlineFileHandoff
    -only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests/testQueuedReceiptCanRefreshToFilesWithoutAnotherAdd
    -only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests/testAcceptedTorrentSurvivesUnreadableFileResponseAndRefreshesWithoutResubmitting
    -only-testing:AnimeCompanionUITests/SeanimeTorBoxUITests/testAlreadyAddedReleaseOpensFilesWithoutAnAccountAdd
  )
fi
if [[ "$test_scope" == streams ]]; then
  # Focus on the clean picker, shared audio filters, and the actual inline
  # uncached download/status/file handoff. Settings/WebDAV cases remain in the
  # broader fixes/focused/full scopes retain all previous regression cases.
  test_arguments=(
    -only-testing:AnimeCompanionUITests/StreamPickerUITests
  )
fi
if [[ "$test_scope" == layout ]]; then
  test_arguments=(
    -only-testing:AnimeCompanionUITests/TabletPresentationUITests
    -only-testing:AnimeCompanionUITests/CatalogUpdatesUITests
    -only-testing:AnimeCompanionUITests/PhaseTwoNavigationUITests/testBrowseDetailRotationRetainsQueryResultsAndGenreNavigation
    -only-testing:AnimeCompanionUITests/SafariExtensionUITests
    -only-testing:AnimeCompanionUITests/MangaExtensionsUITests
    -only-testing:MangaRuntimeTests
  )
fi
if [[ "$test_scope" == reader ]]; then
  test_arguments=(
    -only-testing:AnimeCompanionUITests/WebtoonReaderUITests
    -only-testing:AnimeCompanionUITests/MangaBrowsingUITests
    -only-testing:MangaRuntimeTests
  )
fi
if [[ "$test_scope" == runtime ]]; then
  # Exercise the actual reader presentation as well as the isolated canvas.
  test_arguments=(
    -only-testing:MangaRuntimeTests
    -only-testing:AnimeCompanionUITests/LibraryCustomizationUITests/testNextStartsAtFirstPageAfterRevisitingChapter
    -only-testing:AnimeCompanionUITests/LibraryCustomizationUITests/testPresentedReaderHoldAndRelease
    -only-testing:AnimeCompanionUITests/LibraryCustomizationUITests/testAutoScrollAdvancesThroughPresentedReader
    -only-testing:AnimeCompanionUITests/LibraryCustomizationUITests/testScrollingCrossesChapterBoundaryInBothDirections
  )
fi
if [[ "$test_scope" == visuals ]]; then
  test_arguments=(-only-testing:AnimeCompanionUITests/NativeVisualGalleryUITests)
fi
if [[ "$test_scope" == customization ]]; then
  test_arguments=(-only-testing:AnimeCompanionUITests/LibraryCustomizationUITests -only-testing:AnimeCompanionUITests/ContentAndLibraryControlsUITests -only-testing:AnimeCompanionUITests/ExperienceRedesignUITests -only-testing:AnimeCompanionUITests/FirstRunSetupUITests)
fi
if [[ "$test_scope" == news ]]; then
  test_arguments=(-only-testing:AnimeCompanionUITests/NewsExperienceUITests)
fi
if [[ "$test_scope" == explore ]]; then
  test_arguments=(-only-testing:AnimeCompanionUITests/UnifiedExploreUITests
    -only-testing:AnimeCompanionUITests/AccountSwitcherUITests
    -only-testing:AnimeCompanionUITests/MangaBakaSavedAccountsUITests
    -only-testing:MangaRuntimeTests/MangaBakaSavedAccountsTests)
fi
if [[ "$test_scope" == explore-fixes ]]; then
  result_path="build/ExploreFixes-${device_family}.xcresult"
  screenshot_path="build/explore-fixes-${device_family}-screenshots"
  diagnostic_path="build/explore-fixes-${device_family}-diagnostics"
  test_arguments=(-only-testing:AnimeCompanionUITests/ExploreWidgetFixUITests)
fi
if [[ "$test_scope" == dock-gallery ]]; then
  result_path="build/DockGallery-${device_family}.xcresult"
  screenshot_path="build/dock-gallery-${device_family}-screenshots"
  diagnostic_path="build/dock-gallery-${device_family}-diagnostics"
  test_arguments=(-only-testing:AnimeCompanionUITests/DockAndGalleryFixUITests
    -only-testing:AnimeCompanionUITests/SeriesTitleScrollUITests
    -only-testing:MangaRuntimeTests/CompanionDockScrollToTopTests
    -only-testing:AnimeCompanionUITests/SpotlightPolishUITests
    -only-testing:MangaRuntimeTests/SpotlightLogoBitmapTests
    -only-testing:MangaRuntimeTests/CompanionTabTransitionTests
    -only-testing:MangaRuntimeTests/TabResponsivenessTests
    -only-testing:MangaRuntimeTests/ExternalPlayerStoreTests
    -only-testing:MangaRuntimeTests/DeviceSyncFileAccessTests
    -only-testing:AnimeCompanionUITests/FirstRunSetupUITests/testGuidedSourcesExplainBothRoutesAndReadingBeforeFinish
    -only-testing:AnimeCompanionUITests/TabResponsivenessUITests
    -only-testing:AnimeCompanionUITests/AppearanceNavigationUITests)
  test_arguments+=(-only-testing:MangaRuntimeTests/SettingsPresentationStateTests)
fi
if [[ "$test_scope" == downloads ]]; then
  result_path="build/Downloads-${device_family}.xcresult"
  screenshot_path="build/downloads-${device_family}-screenshots"
  diagnostic_path="build/downloads-${device_family}-diagnostics"
  test_arguments=(-only-testing:MangaRuntimeTests/OfflineDownloadStoreTests)
fi
if [[ "$test_scope" == custom ]]; then
  test_arguments=()
  for name in ${UI_TESTS:?Name the tests to run in UI_TESTS}; do test_arguments+=("-only-testing:$name"); done
fi
test_retry_arguments=(-retry-tests-on-failure -test-iterations 2)
if [[ "$test_scope" == custom ]]; then
  test_retry_arguments=(-test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 600)
fi
if [[ "$test_scope" == customization || "$test_scope" == news || "$test_scope" == explore || "$test_scope" == explore-fixes || "$test_scope" == dock-gallery || "$test_scope" == downloads ]]; then
  test_retry_arguments=(-test-timeouts-enabled YES -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 240)
fi
# Print where the hosted app is stuck when no test result appears for a while,
# into the job log, so a launch hang can be diagnosed from the log alone.
report_stalled_tests() {
  local test_pid="$1" host_pid="" reports=0 waited=0
  while kill -0 "$test_pid" 2>/dev/null && [[ "$reports" -lt 3 ]]; do
    sleep 10
    if [[ -z "$host_pid" ]] || ! kill -0 "$host_pid" 2>/dev/null; then
      host_pid="$(pgrep -f '/AnimeCompanion\.app/AnimeCompanion( |$)' | head -1 || true)"
      waited=0
      continue
    fi
    waited=$((waited + 10))
    [[ "$waited" -ge 270 ]] || continue
    waited=0
    reports=$((reports + 1))
    echo "::group::Stall report $reports: host app $host_pid"
    ps -o pid,stat,etime,%cpu,command -p "$host_pid" 2>/dev/null || true
    sample "$host_pid" 3 -mayDie 2>/dev/null | sed -n '1,220p' || true
    xcrun simctl spawn "$simulator_id" log show --last 4m --style compact \
      --predicate 'process == "AnimeCompanion"' 2>/dev/null | tail -120 || true
    echo "::endgroup::"
  done
}
# A tap that hangs is either a busy app or a slow simulator, and an app that
# doesn't get idle for 24 seconds is probably frozen. Print what the app was
# doing at that moment, so the job log can tell which. A frozen app can also
# leave the test waiting for an answer about the screen: that counts when the
# app itself is busy.
# `sample` can hang on an overloaded Mac, which would keep the next stall from
# being recorded, so it's stopped after 40 seconds.
sample_briefly() {
  local target="$1" output="$2" sampler left=40
  sample "$target" 2 -mayDie > "$output" 2>/dev/null &
  sampler=$!
  while kill -0 "$sampler" 2>/dev/null && [[ "$left" -gt 0 ]]; do sleep 1; left=$((left - 1)); done
  if kill -0 "$sampler" 2>/dev/null; then echo "The recording took too long."; kill -9 "$sampler" 2>/dev/null || true; fi
  wait "$sampler" 2>/dev/null || true
}
report_stalled_taps() {
  local log="$1" last="" line host_pid reports=0 same=0 stalled busy
  while [[ "$reports" -lt 5 ]]; do
    sleep 6
    line="$(tail -n 1 "$log" 2>/dev/null || true)"
    if [[ "$line" == "$last" ]]; then same=$((same + 1)); else same=0; fi
    host_pid="$(pgrep -f '/AnimeCompanion\.app/AnimeCompanion( |$)' | head -1 || true)"
    stalled=no
    if [[ "$line" == *"Synthesize event"* && "$same" -ge 1 ]] || [[ "$line" == *" to idle"* && "$same" -ge 4 ]]; then
      stalled=yes
    elif [[ "$line" == *"Checking existence of"* || "$line" == *" Find the "* ]] && [[ "$same" -ge 1 && -n "$host_pid" ]]; then
      busy="$(ps -o %cpu= -p "$host_pid" 2>/dev/null | tr -d ' ' | cut -d. -f1 || true)"
      [[ "${busy:-0}" -ge 60 ]] && stalled=yes
    fi
    if [[ "$stalled" == yes ]]; then
      reports=$((reports + 1))
      echo "::group::Stalled tap $reports: app ${host_pid:-not running}, load $(sysctl -n vm.loadavg 2>/dev/null || true)"
      if [[ -n "$host_pid" ]]; then
        ps -o pid,stat,etime,%cpu -p "$host_pid" 2>/dev/null || true
        sample_briefly "$host_pid" build/stall.txt
        sed -n '1,200p' build/stall.txt
        # SwiftUI's own frames go deep; the app's are what names the cause.
        echo "AniNext's own frames:"
        grep -E "\(in AnimeCompanion" build/stall.txt | sed -E 's/^[ +!:|]*//' | sort | uniq -c | sort -rn | head -60 || true
      fi
      ps -Ao %cpu,comm -r 2>/dev/null | head -12 || true
      echo "::endgroup::"
      last=""; same=0
    else
      last="$line"
    fi
  done
}
run_tests() {
# PREBUILT_TESTS=1 runs what the "Build simulator tests" job compiled.
if [[ "${PREBUILT_TESTS:-}" == 1 ]]; then
  local plans=(build/Simulator/Build/Products/*.xctestrun)
  if [[ "${#plans[@]}" != 1 || ! -f "${plans[0]}" ]]; then echo "Expected one .xctestrun file"; return 1; fi
  # The tests run without it too, so a change in the file's layout never stops them.
  python3 scripts/no-test-recording.py "${plans[0]}" || true
  local attempt status tap_watcher log="build/test-attempt.log"
  for attempt in 1 2; do
    status=0
    : > "$log"
    report_stalled_taps "$log" &
    tap_watcher=$!
    xcodebuild test-without-building -xctestrun "${plans[0]}" \
      -destination "platform=iOS Simulator,id=$simulator_id" -resultBundlePath "$result_path" \
      "${test_arguments[@]}" "${test_retry_arguments[@]}" -parallel-testing-enabled NO 2>&1 | tee "$log" || status=$?
    kill "$tap_watcher" 2>/dev/null || true
    # A slow new Mac can give up before any test starts. The simulator is warm
    # by then, so try once more; a run that started a test is never repeated.
    if [[ "$status" == 0 || "$attempt" == 2 ]] || grep -q "^Test Case .* started" "$log" \
        || ! grep -qE "Timed out while loading Accessibility|failed to initialize for UI testing|never finished bootstrapping" "$log"; then
      return "$status"
    fi
    echo "No test started because the test runner didn't come up; trying once more."
    rm -rf "$result_path"
  done
fi
xcodebuild test -project AnimeCompanion.xcodeproj -scheme AnimeCompanion \
  -configuration Debug -destination "platform=iOS Simulator,id=$simulator_id" \
  -derivedDataPath build/Simulator -resultBundlePath "$result_path" \
  "${test_arguments[@]}" \
  "${test_retry_arguments[@]}" \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
}
if [[ "$test_scope" == fixes || "$test_scope" == streams || "$test_scope" == layout || "$test_scope" == reader || "$test_scope" == runtime || "$test_scope" == visuals || "$test_scope" == customization || "$test_scope" == news || "$test_scope" == explore || "$test_scope" == explore-fixes || "$test_scope" == dock-gallery || "$test_scope" == downloads || "$test_scope" == custom ]]; then
  # XCTest can otherwise spend the whole job waiting for a process that aborted
  # before its first screen. Keep the actual crash, rather than masking a timeout.
  run_tests &
  native_test_pid=$!
  if [[ "$test_scope" == runtime ]]; then
    report_stalled_tests "$native_test_pid" &
  fi
  python3 scripts/watch-simulator-crash.py "$native_test_pid" "$simulator_id" "$diagnostic_path" &
  background_watcher_pid=$!
  wait "$native_test_pid"
else
  run_tests
fi
