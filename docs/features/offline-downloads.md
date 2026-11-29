# Offline video downloads

Enable **Settings → Downloads → Show Downloads in dock**. The same destination is available in **Appearance & layout → Navigation**, and **Settings → Downloads → Manage downloads** always works with the dock shortcut hidden. Close Settings to apply dock changes.

Choose **Download for offline** below a direct AIOStreams/add-on source, a ready Seanime/TorBox file, or a video in TorBox files. This saves a second copy **on this device**, rather than only preparing a cloud torrent. Uncached torrents still need the existing explicit TorBox submission, then a ready file selection.

The Downloads screen distinguishes queued, connecting, transferring, waiting for Wi-Fi, automatic recovery, paused, failed and ready files. It shows byte progress, transfer speed, estimated time and used storage. Two transfers run at once over Wi-Fi. Pause, resume/retry, restart from beginning and delete work per file. A new selection of the same failed/paused file replaces its old source in the existing row.

Downloads continue after switching apps or locking the screen, using iOS's background download service. Swiping AniNext away can cancel transfers; reopening reconnects to surviving tasks and offers Resume for interrupted ones. Foreground checks run every five seconds, with a 30-second grace period after opening. After 45 seconds without a first byte, or 90 seconds without further data, on usable Wi-Fi, recovery starts a fresh transfer. Three automatic attempts use bounded 2/5/15-second backoff (respecting longer server retry hints); repeated failures stop with an actionable message. Network loss waits for Wi-Fi without consuming the watchdog's retry budget. The foreground watchdog does not claim to run while iOS suspends the app.

Transient network/server errors retry automatically. HTTP access/expiry failures stop, except expired TorBox CDN redirects can be regenerated from the original TorBox permalink. Resume data from rejected ranges or fresh restarts is discarded. iOS schedules background retry dates, so recovery does not depend on a UI timer. Some servers cannot resume. Generic expired signed URLs need a fresh source selection.

Final file size is checked against known transfer/response lengths before it becomes ready. A completed file moved just before an interrupted metadata commit can be recovered on next launch. Storage, access and source failures use separate messages; late callbacks from cancelled tasks cannot modify a replacement attempt.

Ready MP4/M4V/MOV files use a local AVPlayer with on-device episode resume/completion. **Open in…** passes the local file through the iOS share sheet to compatible players, including MKV files. The installed player's import support determines available destinations and may create another copy. Importing a file into another app does not report progress back to AniNext. Download playback does not automatically update AniList. Batch and WebDAV downloads do not guess an episode number.

Files retain embedded tracks. Remote subtitle URLs, HLS/DASH playlists, DRM content, webpages, proxy-dependent sources and raw torrents are not supported by the file downloader. HTTP error pages and manifests returned with HTTP 200 are rejected.

Videos, resumable transfer data and source links stay in protected Application Support storage, excluded from iCloud backup and the app's device sync. Completed items discard their source URL. Reset All cancels background transfers and removes all local downloads. Deleting locally never deletes TorBox's cloud copy.

## Focused device check

1. Confirm Downloads is initially hidden, enable it, close Settings and verify its dock position can be reordered.
2. Download one direct MP4 source and one ready TorBox MKV. Verify visible progress, Wi-Fi-only behavior, pause/resume and background completion.
3. Relaunch during a transfer; verify a matching task reconnects or an interrupted task offers Resume.
4. Enable Airplane Mode. Play the ready MP4, close and resume it. Use Open in… on the MKV and select an installed player.
5. Delete a file and verify storage usage falls without removing the TorBox cloud copy.
6. Try an expired source and a playlist; verify an explanatory failure instead of an offline-ready file.
7. Leave a zero-byte transfer open on Wi-Fi. Verify connecting/recovery states appear, retries stop after the third attempt, and Restart starts a new transfer.
8. Turn Wi-Fi off, then back on. Verify waiting is explicit, the watchdog does not consume retries while offline, and a surviving task reconnects.
9. Force-quit during a transfer, reopen and verify surviving tasks reconnect or an interrupted item offers Resume. Re-select a fresh link for a failed file and verify its row is reused.
10. Reset All with a queued transfer; verify the queue/files stay empty after relaunch.

Automated checks include iOS lifecycle tests with controlled URLSession task callbacks, real HTTP transfers through background and in-process sessions, and core policy tests for retry bounds, connection/grace handling, index migration and file validation. Real provider behavior and locked-device background scheduling still need the device checks above.

## Build 155: completed-file handoff and start latency

The completed URLSession file is moved into an app-owned staging location before changing file protection. If the moved file retains restricted ownership, an app-owned copy is protected and installed instead. A failed save keeps a complete `.pending` copy; Retry saving and relaunch recovery finish that local operation without downloading the video again. Permissions and generic move/write failures are reported separately from a confirmed disk-full condition, including underlying POSIX errors.

Fresh requests and manual retries have no retry delay and use a high-priority scheduling hint. Known transfer sizes are passed to iOS. Zero-byte stalls recover after 45 seconds rather than 90, and automatic retry waits are shorter. These are scheduling/recovery changes, not a measured increase in provider bandwidth; iOS and the source still control actual start time.

Existing build-154 failures occurred before the completed file was retained, so those items may need a fresh transfer after installing build 155. Do not reinstall or clear app data as part of this check.

## Build 156: alternate transport and actionable diagnostics

The build-155 report still reached 100% without retaining a file. That screenshot does not identify which filesystem operation or iOS handoff failed. Failed rows now show the exact stage and safe numeric error chain; **Copy error details** copies only those values, excluding source links, keys and local paths.

If iOS reports a file handoff/write error without confirmed disk exhaustion, the downloader switches once to an in-process compatibility session. File import failures before a complete file was retained use the same fallback. Completed staging files continue to use local Retry saving. You can also select **… → Try compatibility download** on an existing failed row. Switching transport starts a fresh transfer; it cannot reuse a temporary file that iOS never handed over.

**Keep AniNext open for compatibility downloads.** Normal transfers still use the background service. Compatibility mode gets a limited iOS background grace period, then pauses and saves resume data when available. It does not promise indefinite background downloading. Compatibility requests honor retry delays and have a separate task identifier namespace so late callbacks cannot affect another transfer. The source and iOS still determine actual download speed.

The focused iOS suite now performs real 2 MiB loopback HTTP downloads, verifies every installed byte through actual URLSession delegates, and covers both transports, explicit compatibility switching, late cancellation, diagnostic redaction, and confirmed disk-full handling. These fixtures do not reproduce every provider or a physical device's lock state.
