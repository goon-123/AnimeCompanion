import SwiftUI
import AVKit
import AnimeCore

/// Shared action used by add-on streams and TorBox's explicit file choices.
struct OfflineDownloadButton: View {
    let stream: StremioStream
    var anime: Anime? = nil
    var episode: Int? = nil
    var title: String = "Video"
    var provider: String = "AIOStreams"
    var adult = false
    var body: some View {
        if stream.unavailableReason == nil, let url = stream.videoURL {
            OfflineFileDownloadButton(title: title, filename: stream.behaviorHints?.filename ?? url.lastPathComponent,
                provider: provider, anime: anime, episode: episode, adult: adult, resolve: { url })
        }
    }
}

struct OfflineFileDownloadButton: View {
    @ObservedObject private var downloads = OfflineDownloadStore.shared
    let title: String
    let filename: String
    let provider: String
    var anime: Anime? = nil
    var episode: Int? = nil
    var adult = false
    let resolve: () throws -> URL
    @State private var message: String?
    var body: some View {
        Button {
            do {
                let url = try resolve()
                downloads.enqueue(url: url, title: title, filename: filename, provider: provider,
                    anime: anime, episode: episode, adult: adult)
                message = downloads.notice
            } catch { message = error.localizedDescription }
        } label: { Label("Download for offline", systemImage: "arrow.down.circle") }
            .buttonStyle(.borderless).font(.subheadline).disabled(downloads.restoring)
            .accessibilityIdentifier("download-for-offline")
            .alert("Downloads", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil }
            } message: { Text(message ?? "") }
    }
}

struct DownloadsView: View {
    @ObservedObject private var downloads = OfflineDownloadStore.shared
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var playing: OfflineDownload?
    @State private var sharing: OfflineDownload?
    @State private var removing: OfflineDownload?
    @State private var restarting: OfflineDownload?
    private enum Filter: String, CaseIterable { case all = "All", active = "Downloading", ready = "Offline" }
    private var visible: [OfflineDownload] {
        downloads.items.filter {
            (store.includeAdult || !$0.adult) &&
            (query.isEmpty || $0.title.localizedStandardContains(query) || $0.filename.localizedStandardContains(query)) &&
            (filter == .all || (filter == .ready ? $0.state == .ready : $0.state != .ready))
        }
    }
    private var used: Int64 { downloads.items.filter { $0.state == .ready }.reduce(0) { $0 + $1.received } }
    private var footerText: String {
        let compatibility = downloads.items.contains(where: { $0.compatibilityMode == true && $0.state != .ready })
        let lead: String = compatibility
            ? "A transfer is using compatibility mode. Keep AniNext open until it finishes."
            : "Downloads continue when you leave the app or lock your screen. Keep AniNext in the app switcher."
        let network: String = downloads.allowsCellular
            ? "Downloads can use mobile data. A download started before you turned this on finishes on Wi-Fi unless you restart it."
            : "Wi-Fi is required. Turn on Allow cellular downloads to use mobile data."
        return lead + " " + network
    }
    private var connectionSymbol: String {
        switch downloads.connection {
        case .wifi: return "wifi"
        case .cellularAllowed: return "antenna.radiowaves.left.and.right"
        default: return "wifi.slash"
        }
    }
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.down.circle.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your offline collection").font(.headline)
                        Text("\(bytes(used)) saved on this device").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 8)
                Picker("Show downloads", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Toggle(isOn: $downloads.allowsCellular) {
                    Label("Allow cellular downloads", systemImage: "antenna.radiowaves.left.and.right")
                }
                Label(downloads.connection.label, systemImage: connectionSymbol)
                    .font(.caption).foregroundStyle(.secondary)
            } footer: { Text(footerText) }
            if downloads.restoring { ProgressView("Reconnecting downloads…") }
            if let notice = downloads.notice {
                Section {
                    HStack {
                        Text(notice).font(.subheadline)
                        Spacer()
                        Button { downloads.notice = nil } label: { Image(systemName: "xmark.circle") }.accessibilityLabel("Dismiss download message")
                    }
                }
            }
            if visible.isEmpty && !downloads.restoring {
                ContentUnavailableView(query.isEmpty ? "No downloads yet" : "No matching downloads",
                    systemImage: "arrow.down.circle",
                    description: Text(query.isEmpty ? "Choose Download for offline below an AIOStreams source or a ready TorBox video file." : "Try another title or filename."))
            }
            ForEach(visible) { item in
                downloadRow(item)
            }
        }.navigationTitle("Downloads").navigationBarTitleDisplayMode(.inline).searchable(text: $query, prompt: "Search downloads")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Reconnect downloads", systemImage: "arrow.clockwise") { downloads.reconnect() }
                        Button("Settings", systemImage: "gearshape") { navigation.settings.open() }
                    } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Download options")
                }
            }
            .refreshable { downloads.reconnect() }
            .sheet(item: $sharing) { item in OfflineFileShare(url: downloads.fileURL(item)) }
            .fullScreenCover(item: $playing) { item in OfflinePlaybackView(item: item, url: downloads.fileURL(item)) }
            .confirmationDialog("Delete this download?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                if let item = removing {
                    Button("Delete download", role: .destructive) { downloads.remove(item.id); removing = nil }
                }
            } message: { Text("Removes the file and any partial download from this device. Your TorBox cloud copy stays available.") }
            .confirmationDialog("Restart this download?", isPresented: Binding(get: { restarting != nil }, set: { if !$0 { restarting = nil } }), titleVisibility: .visible) {
                if let item = restarting { Button("Restart from beginning") { downloads.restart(item.id); restarting = nil } }
            } message: { Text("Discards the partial transfer and reconnects using its original source link.") }
    }
    private func downloadRow(_ item: OfflineDownload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title).font(.headline).lineLimit(2)
            if let episode = item.episode { Text("Episode \(episode)").font(.subheadline).foregroundStyle(.secondary) }
            Text(item.filename).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack {
                Label(item.state.label, systemImage: item.state == .ready ? "checkmark.circle.fill" : item.state == .waiting ? "wifi.slash" : "arrow.down.circle")
                    .foregroundStyle(item.state == .ready ? Color.green : Theme.accent)
                Spacer()
                Text(bytes(item.received) + (item.expected > 0 && item.state != .ready ? " / " + bytes(item.expected) : ""))
            }.font(.caption)
            if item.state == .downloading {
                if let fraction = item.fraction { ProgressView(value: fraction) }
                if let rate = downloads.rates[item.id], rate > 0 {
                    HStack {
                        Text(bytes(Int64(rate)) + "/s")
                        Spacer()
                        if item.expected > item.received {
                            Text(Duration.seconds(Double(item.expected - item.received) / rate).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)) + " left")
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            } else if item.state == .preparing {
                ProgressView().controlSize(.small)
            }
            if item.compatibilityMode == true && item.state != .ready {
                Label("Compatibility download · Keep AniNext open to finish", systemImage: "iphone")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = item.message { Text(message).font(.caption).foregroundStyle(item.state == .failed ? Color.orange : .secondary) }
            if item.state == .failed, let failure = item.failure {
                Text(failure.summary).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack(spacing: 18) {
                if item.state == .ready {
                    if item.playsInApp { Button { playing = item } label: { Label("Play", systemImage: "play.fill") } }
                    Button { sharing = item } label: { Label("Open in…", systemImage: "square.and.arrow.up") }
                } else {
                    if item.state.canPause { Button { downloads.pause(item.id) } label: { Label("Pause", systemImage: "pause.fill") } }
                    else if item.sourceURL != nil {
                        Button { downloads.resume(item.id) } label: { Label(downloads.hasRetainedFile(item.id) ? "Retry saving" : item.state == .failed ? "Retry" : "Resume", systemImage: "arrow.clockwise") }
                    }
                    if item.sourceURL != nil {
                        Menu {
                            Button("Restart from beginning", systemImage: "arrow.counterclockwise") { restarting = item }
                            if item.compatibilityMode != true {
                                Button("Try compatibility download", systemImage: "iphone") { downloads.useCompatibilityDownload(item.id) }
                            }
                            if let failure = item.failure {
                                Button("Copy error details", systemImage: "doc.on.doc") { UIPasteboard.general.string = failure.summary }
                            }
                            if let animeID = item.animeID {
                                NavigationLink { AnimeDetailView(mediaID: animeID) } label: { Label("Find another source", systemImage: "magnifyingglass") }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Recovery options")
                    }
                }
                Spacer(minLength: 0)
                Button(role: .destructive) { removing = item } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete \(item.title) download")
            }.buttonStyle(.borderless).font(.subheadline)
            if item.state == .ready && !item.playsInApp {
                Text("Use Open in… to send this file to a compatible player such as VidHub or Infuse.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 8).accessibilityIdentifier("offline-download-" + item.id.uuidString)
    }
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
}

struct DownloadsSettingsView: View {
    @AppStorage(AppTabPreferences.storageKey) private var tabsSaved = AppTabPreferences().saved
    var body: some View {
        Form {
            Section {
                Toggle("Show Downloads in dock", isOn: Binding(get: {
                    AppTabPreferences(saved: tabsSaved).visible.contains(.downloads)
                }, set: { shown in
                    var tabs = AppTabPreferences(saved: tabsSaved); tabs.setVisible(.downloads, shown); tabsSaved = tabs.saved
                })).accessibilityIdentifier("downloads-show-in-dock")
                NavigationLink { DownloadsView() } label: { Label("Manage downloads", systemImage: "arrow.down.circle") }
            } footer: { Text("Dock changes apply when Settings closes. Downloads are always available here.") }
            Section("Offline playback") {
                Label("Wi-Fi and cellular downloads", systemImage: "wifi")
                Text("Save direct video files from AIOStreams or ready Seanime/TorBox files. TorBox must finish preparing an uncached release before you can save it to this device.")
                Text("MP4/MOV files can play inside AniNext when their codecs are supported. Use Open in… for MKV and other formats. External players may import their own copy and use extra storage.")
                Text("You can switch apps or lock the screen while downloads continue. iOS schedules background transfers. Swiping AniNext away can stop them; reopen it and tap Resume.")
                Text("Connecting means no video bytes have arrived yet. While connected, AniNext checks stalled transfers while open and attempts recovery up to three times. Use Restart to discard a stuck partial transfer, or choose a fresh source if its link expired. Downloads use Wi-Fi only unless you turn on Allow cellular downloads; a download keeps the rule it started with until you restart it.")
                Text("Downloads belong to this device and are excluded from iCloud sync and backup. Files keep embedded subtitles; separate online subtitle tracks are not downloaded.")
            }.font(.subheadline)
        }.navigationTitle("Downloads").navigationBarTitleDisplayMode(.inline)
    }
}

private struct OfflineFileShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct OfflinePlaybackView: View {
    let item: OfflineDownload
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var playback: PlaybackStore
    @State private var player: AVPlayer?
    @State private var failure: String?
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            VStack {
                HStack {
                    Button("Done") { save(); dismiss() }.buttonStyle(.borderedProminent)
                    Spacer()
                }.padding()
                Spacer()
                if let failure { Text(failure).foregroundStyle(.white).padding().background(.black.opacity(0.8)) }
            }
        }.task {
            do {
                let asset = AVURLAsset(url: url)
                guard try await asset.load(.isPlayable) else { failure = "This video needs another player. Close playback and choose Open in…."; return }
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try? AVAudioSession.sharedInstance().setActive(true)
                let next = AVPlayer(playerItem: AVPlayerItem(asset: asset)); player = next
                if let animeID = item.animeID, let episode = item.episode,
                   let saved = playback.saved(animeID: animeID, episode: episode), !saved.finished {
                    await next.seek(to: CMTime(seconds: saved.position, preferredTimescale: 600))
                }
                next.play()
            } catch { failure = "This file could not play here. Close playback and choose Open in…." }
        }.onDisappear { save(); try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { note in
                guard let current = player?.currentItem, let failed = note.object as? AVPlayerItem, current === failed else { return }
                failure = "Playback stopped. Try Open in… with another player."
            }
    }
    private func save() {
        guard let player else { return }
        player.pause()
        if let animeID = item.animeID, let episode = item.episode {
            playback.saveOfflineProgress(animeID: animeID, episode: episode,
                position: player.currentTime().seconds, duration: player.currentItem?.duration.seconds ?? 0)
        }
    }
}
