import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AnimeCore

/// Backups on this device first, because they always work; then keeping two
/// devices the same.
struct DeviceSyncSettingsView: View {
    @EnvironmentObject private var sync: DeviceSyncStore
    @AppStorage(DeviceSyncStore.dailyBackupKey) private var daily = true
    @State private var confirmDisconnect = false
    @State private var settingUpGitHub = false
    @State private var deleting: BackupFile?
    var body: some View {
        Form {
            backUp
            backups
            if sync.connected { connection } else { choices }
            included
        }.navigationTitle("Sync & backup").navigationBarTitleDisplayMode(.inline)
            .task { await sync.refreshBackups() }
            .refreshable { await sync.refreshBackups() }
            .sheet(isPresented: $settingUpGitHub) { GitHubSyncSetupView() }
            .confirmationDialog("Delete this backup?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { file in
                Button("Delete", role: .destructive) { Task { await sync.deleteBackup(file) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("\($0.title), \($0.date.formatted(date: .abbreviated, time: .shortened))") }
            .confirmationDialog("Turn off sync on this device?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                Button("Turn Off", role: .destructive) { sync.disconnect() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Everything on this device stays. Your other devices keep syncing.") }
    }

    // MARK: Backups

    private var backUp: some View {
        Section {
            Button { Task { await sync.backUpNow() } } label: {
                HStack { Label("Back up now", systemImage: "externaldrive.badge.plus"); Spacer(); if sync.backingUp { ProgressView() } }
            }.disabled(!sync.ready || sync.backingUp || sync.syncing).accessibilityIdentifier("backup-now")
            Button(action: choose) { Label("Restore from a file", systemImage: "folder") }
                .disabled(!sync.ready || sync.syncing).accessibilityIdentifier("backup-choose-file")
            Toggle("Back up every day", isOn: $daily).accessibilityIdentifier("backup-daily")
            if let message = sync.backupMessage { Label(message, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("backup-message") }
            if let error = sync.backupError { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange).accessibilityIdentifier("backup-error") }
        } header: { Text("Backup") } footer: {
            Text("The daily backup is made when you open AniNext. The last 7 are kept.")
        }
    }
    @ViewBuilder private var backups: some View {
        Section {
            if sync.backups.isEmpty { Text("No backups yet").foregroundStyle(.secondary) }
            ForEach(sync.backups) { file in
                HStack(spacing: 12) {
                    Button { Task { await sync.openBackup(file.url) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.title).foregroundStyle(.primary)
                            Text(file.date.formatted(date: .abbreviated, time: .shortened) + " · " + Int64(file.size).formatted(.byteCount(style: .file)))
                                .font(.footnote).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Restores this backup").accessibilityIdentifier("backup-file-" + (file.kind.map { "\($0)" } ?? "other"))
                    ShareLink(item: file.url) { Image(systemName: "square.and.arrow.up").frame(width: 36, height: 36).contentShape(Rectangle()) }
                        .buttonStyle(.borderless).accessibilityLabel("Share \(file.title)").accessibilityIdentifier("backup-share")
                }
                .swipeActions { Button("Delete", systemImage: "trash") { deleting = file }.tint(.red) }
                .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { deleting = file } }
            }
        } header: { Text("On this device") } footer: {
            Text("Tap one to restore it. They are also in the Files app: On My \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"), AniNext, Backups. You can drop a backup in there too. Deleting or resetting AniNext deletes them, so now and then share one to iCloud Drive.")
        }
    }
    private func choose() {
        BackupFilePicker.shared.present(types: [.json, .data, .content, .item]) { url in
            guard let url else { return }
            Task { await sync.openBackup(url, copied: true) }
        }
    }

    // MARK: Sync

    private var choices: some View {
        Section {
            Button { settingUpGitHub = true } label: {
                way("GitHub", "Works however AniNext was signed. Needs a free account.", symbol: "arrow.triangle.2.circlepath")
            }.accessibilityIdentifier("device-sync-github")
            Button(action: chooseFolder) { way("iCloud Drive folder", "Choose the same folder on both devices.", symbol: "folder.badge.plus") }
                .accessibilityIdentifier("device-sync-choose-folder")
            if sync.iCloudAvailable {
                Button { Task { await sync.connectAutomatically() } } label: { way("iCloud", "Nothing to set up.", symbol: "icloud") }
                    .accessibilityIdentifier("device-sync-automatic")
            }
            status
        } header: { Text("Keep iPhone and iPad the same") } footer: {
            Text(sync.iCloudAvailable ? "Choose the same way on both devices."
                : "Choose the same way on both devices. iCloud on its own needs an app signed with iCloud, and this copy isn't.")
        }.disabled(!sync.ready || sync.syncing)
    }
    private var connection: some View {
        Section {
            LabeledContent("Syncing with", value: sync.folderName.isEmpty ? "Not reachable" : sync.folderName).accessibilityIdentifier("device-sync-place")
            if let date = sync.lastChecked { LabeledContent("Last checked") { Text(date, style: .relative).foregroundStyle(.secondary) } }
            Button { Task { await sync.syncNow() } } label: {
                HStack { Label("Sync now", systemImage: "arrow.triangle.2.circlepath"); Spacer(); if sync.syncing { ProgressView() } }
            }.disabled(sync.syncing || !sync.ready).accessibilityIdentifier("device-sync-now")
            if sync.location == .github {
                Button { Task { await copyToken() } } label: { Label("Copy the token for another device", systemImage: "doc.on.doc") }.accessibilityIdentifier("device-sync-copy-token")
                Button { settingUpGitHub = true } label: { Label("Paste a new token", systemImage: "key") }.disabled(sync.syncing)
            }
            status
            Button("Turn off sync on this device", role: .destructive) { confirmDisconnect = true }.disabled(sync.syncing)
                .accessibilityIdentifier("device-sync-disconnect")
        } header: { Text("Keep iPhone and iPad the same") } footer: {
            Text("Syncs when you open AniNext, a moment after you change something, and when you leave. Both devices need this version of AniNext or a later one.")
        }
    }
    @ViewBuilder private var status: some View {
        if let copied { Label(copied, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(.secondary) }
        if let message = sync.message { Text(message).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("device-sync-message") }
        if let error = sync.setupError { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange).accessibilityIdentifier("device-sync-setup-error") }
        if let error = sync.error { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange).accessibilityIdentifier("device-sync-error") }
        if let notice = sync.extensionNotice { Text(notice).font(.footnote).foregroundStyle(.orange) }
    }
    private func way(_ title: String, _ detail: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) { Text(title).foregroundStyle(.primary); Text(detail).font(.footnote).foregroundStyle(.secondary) }
        } icon: { Image(systemName: symbol) }
    }
    @State private var copied: String?
    /// The clipboard is shared with the person's other devices, and forgets it after five minutes.
    private func copyToken() async {
        guard let token = await sync.gitHubToken() else { return }
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: token]], options: [.expirationDate: Date().addingTimeInterval(300)])
        copied = "Copied for 5 minutes. On the other device, choose GitHub and paste it."
    }
    private func chooseFolder() {
        BackupFilePicker.shared.present(types: [.folder], copies: false) { url in
            guard let url else { return }
            do {
                let bookmark = try DeviceSyncFiles.bookmarkSelection(url)
                Task { await sync.connect(bookmark: bookmark) }
            } catch { sync.setupError = error.localizedDescription }
        }
    }

    private var included: some View {
        Section {
            Label("Local titles, categories and chapter progress", systemImage: "books.vertical")
            Label("Links between MangaBaka and sources", systemImage: "link")
            Label("Extensions, pinned sources and which are on", systemImage: "puzzlepiece.extension")
            Label("Theme, layouts, Home, feeds and reader settings", systemImage: "slider.horizontal.3")
            Label("Video player and resume positions", systemImage: "play.rectangle")
        } header: { Text("What's included") } footer: {
            Text("Extensions download again on each device. Sign-ins, keys, settings of a source, video add-ons, website sessions and downloads stay on this device. AniList and MangaBaka keep your lists themselves.")
        }
    }
}

/// One token, made once and pasted on each device.
private struct GitHubSyncSetupView: View {
    @EnvironmentObject private var sync: DeviceSyncStore
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var connecting = false
    var body: some View {
        AppNavigationStack {
            Form {
                Section {
                    Link(destination: GitHubSync.tokenPage) { Label("Open GitHub", systemImage: "safari") }.accessibilityIdentifier("github-open")
                } header: { Text("1. Make a token") } footer: {
                    Text("Sign in. Set Expiration to \u{201C}No expiration\u{201D}, scroll down, tap Generate token and copy it. Only \u{201C}gist\u{201D} is ticked, so it can't reach your projects.")
                }
                Section {
                    HStack {
                        SecureField("ghp_…", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done).onSubmit(connect)
                            .accessibilityIdentifier("github-token")
                        PasteButton(payloadType: String.self) { values in
                            let pasted = values.first ?? ""
                            Task { @MainActor in token = pasted.trimmingCharacters(in: .whitespacesAndNewlines) }
                        }.labelStyle(.iconOnly).buttonBorderShape(.capsule)
                    }
                    Button(action: connect) { HStack { Text("Connect"); Spacer(); if connecting { ProgressView() } } }
                        .disabled(token.isEmpty || connecting || !sync.ready || sync.syncing).accessibilityIdentifier("github-connect")
                    if let error = sync.setupError { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange).accessibilityIdentifier("github-error") }
                } header: { Text("2. Paste it here") } footer: {
                    Text("On your other device, paste the same token. There's no need to make a second one.")
                }
                Section { } footer: {
                    Text("AniNext keeps one secret gist called \u{201C}\(GitHubSync.title)\u{201D} in your account. It is encrypted with your token before it leaves this device, so GitHub can't read it. The token stays in this device's Keychain.")
                }
            }.navigationTitle("Sync with GitHub").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .onAppear { sync.setupError = nil }
        }
    }
    private func connect() {
        guard !token.isEmpty, !connecting else { return }
        connecting = true
        Task {
            let connected = await sync.connectGitHub(token: token)
            connecting = false
            if connected { dismiss() }
        }
    }
}
