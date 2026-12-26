# Sync and backup

Settings, Storage & performance, Sync & backup.

## Backups

A backup is one JSON file (`DeviceSyncBackup`). `BackupFolder` keeps them in the app's
Documents folder, `Backups`, which Files shows under On My iPhone, AniNext. It needs no
entitlement. One is made a day when the app is opened (7 kept), one before each restore (3
kept), and one with "Back up now" (never deleted by the app). A file put there by hand is
listed too. Deleting or resetting the app deletes them.

A backup opens from the list, from the picker (`BackupFilePicker`, which copies the file) or
with "Open in AniNext". `RestoreBackupView` shows what it holds and restores the parts left
on: library, sources, settings. Its values replace the same values here; other titles stay.

## Sync

Three ways, the same on both devices:

- **GitHub** (`GitHubSync`, `GitHubSyncFolder`): a secret gist called "AniNext sync" in the
  person's account, reached with a token that has only the `gist` permission. Each file is
  compressed and encrypted (ChaChaPoly) with a key made from the token by HKDF, so devices
  need the same token. The token is in the Keychain, never in a backup. It is sent only to
  api.github.com. A file is at most 9.5 MB. An unchanged gist costs one conditional request.
- **A folder in iCloud Drive**: needs the permission iOS gives when the folder is picked,
  kept as a bookmark. The app makes `AnimeCompanion Sync` inside it.
- **iCloud on its own**: only when the app is signed with iCloud Documents and the
  `iCloud.com.animecompanion.ios` container. The unsigned IPA doesn't have it and signing
  tools usually drop it, so the page only offers it when `automaticAvailable()` says so.

A pass runs on launch, on return, every 30 seconds while open, a moment after a change and
when the app is left. There is no sync while the app is closed.

## How changes merge

Every device writes only its own file: a `DeviceSyncDocument` with a clock for each entry
(setting, title, chapter position, category, link, extension). Everyone merges all files; the
later clock wins, and a deletion is an entry without a value. `DeviceSyncJournal` keeps what
was really applied on this device, so a failed extension download isn't mistaken for a
removal. On a first connection the values already in the sync place win, and titles that are
only on this device are added.

- Entries this version doesn't know are left out, never a reason to refuse a file.
- Categories with the same name become one; every device keeps the same one.
- A pass without news neither writes nor applies anything.
- A journal that can't be read starts over, as on a first connection.
- A file from a newer *format* version is refused with a message.
- Limits: 48 MB a file, 64 devices, 5,000 titles, 256 extensions.

Extensions are downloaded again on each device, eight in a pass, and passes follow each other
until all are there. The repository's current version is taken when it is at least as new as
the other device's, which may no longer be published. One that fails doesn't hold up the
rest; it is named on the Sync & backup page and tried again later.

Not included: sign-ins, keys, a source's own settings, video add-ons, website sessions and
downloads.

## Checks

Core: `DeviceSyncTests`, `BackupAndGitHubSyncTests`. In the app: `BackupFolderTests`,
`DeviceSyncFileAccessTests`. Screens: `BackupUITests`. Two real devices are still needed for
the GitHub and iCloud Drive routes.
