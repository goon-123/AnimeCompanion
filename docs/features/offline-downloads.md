# Offline video downloads

Enable **Settings → Downloads → Show Downloads in dock**. The same destination is available in **Appearance & layout → Navigation**, and **Settings → Downloads → Manage downloads** always works with the dock shortcut hidden. Close Settings to apply dock changes.

Choose **Download for offline** below a direct AIOStreams/add-on source, a ready Seanime/TorBox file, or a video in TorBox files. This saves a second copy **on this device**, rather than only preparing a cloud torrent. Uncached torrents still need the existing explicit TorBox submission, then a ready file selection.

The Downloads screen shows queued, active, paused, failed and ready files, byte progress and used storage. Two transfers run at once over Wi-Fi. Pause, resume/retry and delete work per file. Some servers cannot resume; those transfers restart. Expired signed URLs need a fresh source selection. iOS manages background scheduling, and force-quitting can interrupt transfers.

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
7. Reset All with a queued transfer; verify the queue/files stay empty after relaunch.
