# Aniyomi in Find streams

Version 0.63.0 / build 158 restores the archived runtime for a focused Aniyomi anime workflow on top of 0.62.4. The former multi-system extension hub, reading library and repository-system chooser remain archived.

Open an anime → Find streams → Aniyomi. Only installed `aniyomi-desktop` anime sources are searched; mature sources follow the existing anime content preference. The runtime starts lazily when this tab is opened. Streaming add-ons and Seanime/TorBox retain their existing tabs and behavior.

Each source gets its own result card. English/romaji aliases are tried, but automatic selection requires one exact normalized title and an unambiguous episode number. Seasons, duplicate matches and missing episode numbers require Choose title or episode. Numeric season metadata is also checked. A selected match is shown above its video qualities. Refresh, changing episodes and leaving the tab cancel previous lookups and discard late results. One source failing does not stop the others.

Manage sources opens a sheet scoped to Aniyomi anime, with Installed and Browse, language/name search, source settings, install/update/remove and repositories. Repository entry is inline and uses the fixed Aniyomi/anime identity: pasting never changes a sheet route or dismisses Find streams. Add validates HTTPS, saves only on the Add action, and shows failures in place. Existing extension data is reused when still present on the same installation; sources from an Android app are not automatically imported.

Direct streams without required headers use the selected external player and the current AniList/episode context. Header-dependent streams use the bundled in-app player with their source headers. External subtitles remain selectable. Header-dependent inline playback does not report watched progress to AniList; the existing external-player tracking follows its usual settings. Magnet results require an explicit TorBox action; no alternate torrent service is introduced. Source-provided episode numbering still needs device review.

## Runtime provenance and builds

The pinned Dart bridge, backend JAR checksum, OpenJDK Zero interpreter and build scripts are restored from `archive/anymex-0.60.6-build141` (`9bdab22031d3049cd2bac0ac5b66b11b1009abae`). The unchanged compatibility runtime retains internal registrations for all eleven former managers to preserve its tested storage format; only Aniyomi anime is exposed or searched by the restored native UI. No JIT or external server is required. License and source notices are bundled in `ExtensionRuntimeNotices.txt`.

CI reuses the verified framework artifact only when every runtime source input matches the archived commit and the toolchain matches. Missing/expired artifacts trigger a source rebuild. The simulator startup check opens real runtime storage and verifies Aniyomi registration; the JVM simulator slice is a stub, so actual Aniyomi APK execution and playback require a signed physical iPhone/iPad. Device packaging fails when frameworks, native assets or JVM resources are missing. Native simulator regression builds can still use `project.yml`; releases use `project-anymex.yml`.

## Device review

1. Open Find streams → Aniyomi, install a source in Manage if needed, and search the current series/episode.
2. Check an exact match and an ambiguous title/season; manually select a title and episode and verify the match label and video quality.
3. Change episodes during loading, switch tabs and refresh; previous episode results must disappear.
4. Test an external direct stream, a header-dependent inline stream and subtitles. Verify that a failed source leaves other results usable.
5. Add a repository by pasting, install a source, close/reopen the app and confirm it remains installed. Test source preferences/removal. Confirm existing reading, downloads and normal playback continue.
