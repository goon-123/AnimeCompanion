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

/// The one coming in large on top, what else is in line, and every show that
/// plays without a connection.
struct DownloadsView: View {
    var body: some View {
        GeometryReader { geometry in DownloadsPage(viewport: SpotlightViewport(geometry)).environment(\.panelFill, Spotlight.panel) }
    }
}

private enum DownloadAction: Identifiable {
    case remove(OfflineDownload), restart(OfflineDownload)
    var item: OfflineDownload { switch self { case .remove(let item), .restart(let item): return item } }
    var id: String { switch self { case .remove(let item): return "remove-\(item.id)"; case .restart(let item): return "restart-\(item.id)" } }
}

private struct DownloadsPage: View {
    let viewport: SpotlightViewport
    @ObservedObject private var downloads = OfflineDownloadStore.shared
    @ObservedObject private var shows = DownloadShows.shared
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPresented) private var isPresented
    @Environment(\.closePage) private var closePage
    @AppStorage(OfflineShowOrder.storageKey) private var order = OfflineShowOrder.newest
    @AppStorage(HomePageColor.storageKey) private var takesColor = true
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var searching = false
    @FocusState private var typing: Bool
    @State private var playing: OfflineDownload?
    @State private var sharing: OfflineDownload?
    @State private var confirming: DownloadAction?
    /// The download on the picture, by its ID.
    @State private var chosen: String?
    @State private var passed = false
    @State private var accent: PosterAccent?
    /// Cards showing all of their episodes.
    @State private var unfolded = Set<String>()
    private enum Filter: String, CaseIterable { case all = "All", active = "Downloading", ready = "Offline" }

    /// Opened from another page, it keeps that page's bar and its way back.
    private var pushed: Bool { isPresented && closePage == nil }
    private var allowed: [OfflineDownload] { downloads.items.filter { store.includeAdult || !$0.adult } }
    private func matches(_ item: OfflineDownload) -> Bool {
        query.isEmpty || item.title.localizedStandardContains(query) || item.filename.localizedStandardContains(query)
    }
    private var fill: Color {
        guard takesColor, let accent else { return Theme.background }
        return accent.pageTint(dark: scheme == .dark).color
    }

    var body: some View {
        let allowed = self.allowed, found = allowed.filter(matches)
        // On the picture: whatever is coming in now, unless only finished files are asked for.
        let live = filter == .ready ? [] : found.filter { $0.state == .downloading || $0.state == .preparing }
        let line = filter == .ready ? [] : found.filter { item in item.state != .ready && !live.contains { $0.id == item.id } }
        let ready = filter == .active ? [] : found.offlineShows(order: order)
        let first = live.first { $0.id.uuidString == chosen } ?? live.first
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if live.isEmpty { SpotlightTopMarker(top: viewport.top, passed: $passed); Color.clear.frame(height: pushed ? 8 : Spotlight.header) }
                else { hero(live) }
                VStack(alignment: .leading, spacing: 32) {
                    summary(allowed)
                    if !line.isEmpty { inLine(line) }
                    if !ready.isEmpty { offline(ready) }
                    if live.isEmpty && line.isEmpty && ready.isEmpty && !downloads.restoring { empty }
                    Text(footnote).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Spotlight.margin).padding(.top, live.isEmpty ? 10 : 26).padding(.bottom, 32)
                .frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .animation(AppMotion.content(reduceMotion), value: filter)
        }
        .background { fill.ignoresSafeArea() }.animation(Spotlight.change(reduceMotion), value: accent)
        .overlay(alignment: .top) { if !pushed { header(onPicture: !live.isEmpty && !passed) } }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Downloads").navigationBarTitleDisplayMode(.inline).toolbar(pushed ? .visible : .hidden, for: .navigationBar)
        .toolbar { if pushed { ToolbarItem(placement: .topBarTrailing) { more } } }
        .refreshable { downloads.reconnect() }
        .task(id: allowed.compactMap(\.animeID)) { await shows.load(allowed.compactMap(\.animeID), store: store) }
        .task(id: first.map { "\($0.id)-\(shows.revision)" }) { await findColor(first) }
        .sheet(item: $sharing) { item in OfflineFileShare(url: downloads.fileURL(item)) }
        .fullScreenCover(item: $playing) { item in OfflinePlaybackView(item: item, url: downloads.fileURL(item)) }
        .confirmationDialog(question, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible, presenting: confirming) { action in
            switch action {
            case .remove(let item): Button("Delete download", role: .destructive) { withAnimation(AppMotion.content(reduceMotion)) { downloads.remove(item.id) } }
            case .restart(let item): Button("Restart from beginning") { downloads.restart(item.id) }
            }
        } message: { action in
            switch action {
            case .remove: Text("Removes the file and any partial download from this device. Your TorBox cloud copy stays available.")
            case .restart: Text("Discards the partial transfer and reconnects using its original source link.")
            }
        }
        .accessibilityIdentifier("downloads-page")
    }
    private var question: String {
        switch confirming {
        case .restart(let item): return "Restart \(item.name)?"
        case .remove(let item): return "Delete \(item.name)?"
        case nil: return ""
        }
    }
    private func artwork(_ item: OfflineDownload) -> HomeArtwork { .anime(shows.anime(item, store: store)) }
    private func findColor(_ item: OfflineDownload?) async {
        guard let item else { if accent != nil { accent = nil }; return }
        let found = await SpotlightColor.find(artwork(item), extensions: extensions)
        guard !Task.isCancelled, accent != found else { return }
        accent = found
    }

    // MARK: Header

    private func header(onPicture: Bool) -> some View {
        SpotlightHeader(onPicture: onPicture, fill: fill, refreshing: downloads.restoring) {
            if searching { field } else { SpotlightHeaderTitle(title: "Downloads") }
        } actions: {
            if searching {
                Button("Cancel") { endSearch() }.font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44).padding(.horizontal, 6)
                    .accessibilityIdentifier("downloads-search-cancel")
            } else {
                if !allowed.isEmpty {
                    Button { withAnimation(.easeOut(duration: 0.2)) { searching = true }; typing = true } label: { SpotlightHeaderIcon(symbol: "magnifyingglass") }
                        .buttonStyle(.plain).accessibilityLabel("Search downloads").accessibilityIdentifier("downloads-search-open")
                }
                more
            }
        }
    }
    private var more: some View {
        Menu {
            Button("Reconnect downloads", systemImage: "arrow.clockwise") { downloads.reconnect() }
            Button("Settings", systemImage: "gearshape") { navigation.settings.open() }
        } label: { SpotlightHeaderIcon(symbol: "ellipsis") }.menuStyle(.button).buttonStyle(.plain)
            .accessibilityLabel("Download options").accessibilityIdentifier("downloads-options")
    }
    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Title or file name", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .focused($typing).onSubmit { typing = false }.accessibilityIdentifier("downloads-search")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 30, height: 40).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }.padding(.leading, 13).padding(.trailing, 5).frame(minHeight: 40).background(Color.primary.opacity(0.14), in: Capsule())
    }
    private func endSearch() { query = ""; typing = false; withAnimation(.easeOut(duration: 0.2)) { searching = false } }

    // MARK: Coming in now

    private func hero(_ live: [OfflineDownload]) -> some View {
        SpotlightHero(titles: live.map { SpotlightTitle(id: $0.id.uuidString, artwork: artwork($0), title: $0.name) }, viewport: viewport,
                      height: viewport.isWide ? 440 : max(400, min(560, viewport.height * 0.54)), fill: fill, identifier: "downloads-now", selection: $chosen, passed: $passed) { title in
            if let item = live.first(where: { $0.id.uuidString == title.id }), let id = item.animeID {
                AnimeLink(id: id, preview: shows.known(id, store: store)) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain)
                    .accessibilityLabel("Open \(item.title)")
            } else { Color.clear.accessibilityHidden(true) }
        } info: { title in
            if let item = live.first(where: { $0.id.uuidString == title.id }) { current(item) }
        }
    }
    private func current(_ item: OfflineDownload) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                figure(item).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    if let rate = downloads.rates[item.id], rate > 0, item.state == .downloading {
                        Text(bytes(Int64(rate)) + " a second").font(.subheadline.weight(.semibold))
                        if let left = timeLeft(item, rate: rate) { Text(left).font(.subheadline).foregroundStyle(.secondary) }
                    } else { Text(item.state == .preparing ? "Connecting to the source…" : "Downloading").font(.subheadline.weight(.semibold)) }
                }.lineLimit(2).minimumScaleFactor(0.8)
            }.dynamicTypeSize(...DynamicTypeSize.accessibility1).accessibilityElement(children: .combine)
            Text(item.name).font(.title3.weight(.bold)).lineLimit(2).padding(.top, 12)
            Text(sizes(item) + " · " + item.filename).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).padding(.top, 3)
            DownloadBar(fraction: item.fraction ?? 0, color: Theme.accent, height: 5).padding(.top, 12)
            details(item)
            HStack(spacing: 10) {
                Button { downloads.pause(item.id) } label: {
                    Label("Pause", systemImage: "pause.fill").font(.callout.weight(.bold)).frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.primary.opacity(0.16), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityLabel("Pause \(item.name)")
                recovery(item) { SpotlightRound(symbol: "ellipsis") }
                Button { confirming = .remove(item) } label: { SpotlightRound(symbol: "trash") }.buttonStyle(.plain).accessibilityLabel("Delete \(item.name)")
            }.padding(.top, 16)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("offline-download-" + item.id.uuidString)
    }
    /// The share that is here, or its size while the whole size is unknown.
    @ViewBuilder private func figure(_ item: OfflineDownload) -> some View {
        if item.state == .preparing && item.received == 0 { ProgressView().controlSize(.large).tint(Theme.accent).frame(height: 84) }
        else if let fraction = item.fraction {
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(Int(fraction * 100), format: .number).font(.system(size: 128, weight: .black).width(.condensed)).tracking(-5).contentTransition(.numericText())
                Text("%").font(.system(size: 52, weight: .black).width(.condensed))
            }.lineLimit(1).fixedSize().padding(.vertical, -20)
        } else { Text(bytes(item.received)).font(.system(size: 62, weight: .black).width(.condensed)).lineLimit(1).fixedSize() }
    }
    private func timeLeft(_ item: OfflineDownload, rate: Double) -> String? {
        guard item.expected > item.received, rate > 0 else { return nil }
        let left = Duration.seconds(Double(item.expected - item.received) / rate)
        return left.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2, fractionalPart: .hide)) + " left"
    }

    // MARK: Everything together

    private func summary(_ allowed: [OfflineDownload]) -> some View {
        let ready = allowed.filter { $0.state == .ready }
        return VStack(alignment: .leading, spacing: 18) {
            if let notice = downloads.notice { message(notice) }
            if !allowed.isEmpty {
                MangaBakaFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(Filter.allCases, id: \.self) { value in
                        let count = value == .all ? allowed.count : value == .ready ? ready.count : allowed.count - ready.count
                        Button { filter = value } label: { SpotlightChip(title: "\(value.rawValue) \(count)", selected: filter == value) }.buttonStyle(.plain)
                            .accessibilityAddTraits(filter == value ? .isSelected : []).accessibilityIdentifier("downloads-filter-" + value.rawValue.lowercased())
                    }
                }
            }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 18, weight: .medium)).frame(width: 26).accessibilityHidden(true)
                    Text("On this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")").font(.callout.weight(.semibold))
                    Spacer(minLength: 8)
                    Text(bytes(ready.reduce(0) { $0 + $1.received })).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }.frame(minHeight: 48).accessibilityElement(children: .combine).accessibilityIdentifier("downloads-total")
                Spotlight.line.frame(height: 1)
                Toggle(isOn: $downloads.allowsCellular) {
                    HStack(spacing: 12) {
                        Image(systemName: connectionSymbol).font(.system(size: 18, weight: .medium)).frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Use mobile data").font(.callout.weight(.semibold))
                            Text(downloads.connection.label).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }.tint(Theme.accent).frame(minHeight: 62).accessibilityIdentifier("downloads-cellular")
            }
            if downloads.restoring { HStack(spacing: 10) { ProgressView(); Text("Reconnecting downloads…").font(.subheadline).foregroundStyle(.secondary) } }
        }
    }
    private func message(_ notice: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(notice).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button { downloads.notice = nil } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).frame(width: 36, height: 36).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Dismiss download message")
        }.padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6).panelBackground(16)
    }
    private var connectionSymbol: String {
        switch downloads.connection {
        case .wifi: return "wifi"
        case .cellularAllowed: return "antenna.radiowaves.left.and.right"
        default: return "wifi.slash"
        }
    }
    private var footnote: String {
        var parts = [downloads.items.contains { $0.compatibilityMode == true && $0.state != .ready }
            ? "A download is using compatibility mode. Keep AniNext open until it finishes."
            : "Downloads go on when you leave the app or lock the screen. Keep AniNext in the app switcher."]
        parts.append(downloads.allowsCellular ? "A download started before you turned on mobile data finishes on Wi-Fi unless you restart it."
                     : "They use Wi-Fi until you turn on mobile data.")
        if downloads.items.contains(where: { $0.state == .ready && !$0.playsInApp }) { parts.append("Some files, such as MKV, play in another player: tap Open in… and choose VidHub or Infuse.") }
        return parts.joined(separator: " ")
    }
    @ViewBuilder private var empty: some View {
        if query.isEmpty && filter == .all {
            LibraryEmpty(title: "No downloads yet", symbol: "arrow.down.circle",
                         detail: "Choose Download for offline below an AIOStreams source or a ready TorBox video file.") { EmptyView() }
        } else {
            LibraryEmpty(title: query.isEmpty ? "Nothing here now" : "No matching downloads", symbol: query.isEmpty ? "arrow.down.circle" : "magnifyingglass",
                         detail: query.isEmpty ? (filter == .ready ? "Finished downloads appear here." : "Downloads that are running or waiting appear here.") : "Try another title or file name.") {
                Button("Show all downloads") { filter = .all; endSearch() }.buttonStyle(.bordered)
            }
        }
    }
    private func heading(_ title: String) -> some View { Text(title).wideText(21).accessibilityAddTraits(.isHeader) }

    // MARK: In line

    private func inLine(_ items: [OfflineDownload]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("In line")
            ForEach(items) { item in
                HStack(alignment: .center, spacing: 12) {
                    HomeCover(artwork: artwork(item), width: 54, cornerRadius: 9).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.callout.weight(.semibold)).lineLimit(2)
                        Text(item.episode.map { "Episode \($0)" } ?? item.filename).font(.footnote).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                        Text(status(item)).font(.footnote).foregroundStyle(color(item)).lineLimit(3)
                        DownloadBar(fraction: item.fraction ?? 0, color: color(item), height: 3).padding(.top, 5)
                    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    if item.state.canPause { button("Pause", symbol: "pause.fill") { downloads.pause(item.id) }.accessibilityLabel("Pause \(item.name)") }
                    else if item.sourceURL != nil {
                        let title = downloads.hasRetainedFile(item.id) ? "Retry saving" : item.state == .failed ? "Retry" : "Resume"
                        button(title, symbol: item.state == .failed ? "arrow.clockwise" : nil) { downloads.resume(item.id) }.accessibilityLabel("\(title) \(item.name)")
                    }
                    recovery(item) { Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 44).contentShape(Rectangle()) }
                }
                .padding(.vertical, 10).padding(.trailing, -10)
                .accessibilityElement(children: .contain).accessibilityIdentifier("offline-download-" + item.id.uuidString)
            }
        }
    }
    private func button(_ title: String, symbol: String? = nil, accented: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.footnote.weight(.bold)) }
                Text(title).lineLimit(1).fixedSize()
            }.font(.subheadline.weight(.bold)).foregroundStyle(accented ? Theme.accent : Color.primary).padding(.horizontal, 14).frame(minHeight: 44)
                .background(accented ? Theme.accent.opacity(0.18) : Color.primary.opacity(0.12), in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    /// What the store says about it, or where it stands in plain words.
    private func status(_ item: OfflineDownload) -> String {
        if item.compatibilityMode == true && item.state.hasTransfer { return "Compatibility download, keep AniNext open" }
        if let message = item.message, !message.isEmpty { return message }
        switch item.state {
        case .queued: return "Waiting its turn"
        case .paused: return item.received > 0 ? "Paused, " + sizes(item) : "Paused"
        case .retrying: return "Trying again"
        case .waiting: return downloads.connection.allowsTransfer ? item.state.label : downloads.connection.label
        default: return item.state.label
        }
    }
    private func color(_ item: OfflineDownload) -> Color {
        switch item.state {
        case .failed: return StatusPalette.red
        case .waiting, .retrying: return Spotlight.time
        case .downloading, .preparing: return Theme.accent
        default: return .secondary
        }
    }
    /// Anything else to know about the one on the picture.
    @ViewBuilder private func details(_ item: OfflineDownload) -> some View {
        if item.compatibilityMode == true || item.message?.isEmpty == false {
            Text(item.compatibilityMode == true ? "Compatibility download, keep AniNext open to finish" : item.message ?? "")
                .font(.footnote).foregroundStyle(.secondary).lineLimit(2).padding(.top, 8)
        }
    }
    private func recovery<Label: View>(_ item: OfflineDownload, @ViewBuilder label: () -> Label) -> some View {
        Menu {
            if item.sourceURL != nil {
                Button("Restart from beginning", systemImage: "arrow.counterclockwise") { confirming = .restart(item) }
                if item.compatibilityMode != true {
                    Button("Try compatibility download", systemImage: "iphone") { downloads.useCompatibilityDownload(item.id) }
                }
            }
            if let failure = item.failure { Button("Copy error details", systemImage: "doc.on.doc") { UIPasteboard.general.string = failure.summary } }
            if let id = item.animeID {
                NavigationLink(value: AnimeRoute(id: id)) { SwiftUI.Label("Find another source", systemImage: "magnifyingglass") }
            }
            Section(item.filename) { Button("Delete download", systemImage: "trash", role: .destructive) { confirming = .remove(item) } }
        } label: { label() }.menuStyle(.button).buttonStyle(.plain).accessibilityLabel("Recovery options for " + item.name)
    }

    // MARK: Ready offline

    private func offline(_ ready: [OfflineShow]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                heading("Ready offline")
                Spacer(minLength: 8)
                if ready.count > 1 {
                    Menu {
                        ForEach(OfflineShowOrder.allCases) { value in MenuChoice(title: value.title, selected: order == value) { order = value } }
                    } label: { SpotlightLink(title: order.title) }.menuStyle(.button).buttonStyle(.plain)
                        .accessibilityLabel("Order").accessibilityValue(order.title).accessibilityIdentifier("downloads-order")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: viewport.isWide ? 2 : 1), spacing: 14) {
                ForEach(ready) { card($0) }
            }.padding(.horizontal, viewport.isWide ? 0 : -4)
        }
    }
    private func card(_ show: OfflineShow) -> some View {
        let anime = shows.anime(show.items[0], store: store), all = unfolded.contains(show.id), items = show.shown(all: all)
        return VStack(alignment: .leading, spacing: 0) {
            top(show, anime: anime)
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item.id != items.first?.id { Spotlight.line.frame(height: 1) }
                    episode(item, of: show)
                }
                if items.count < show.items.count {
                    Spotlight.line.frame(height: 1)
                    Button { _ = withAnimation(AppMotion.content(reduceMotion)) { unfolded.insert(show.id) } } label: {
                        Text("Show \(show.items.count - items.count) more").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("downloads-more-" + show.id)
                }
            }.padding(.leading, 16).padding(.trailing, 6).padding(.bottom, 4)
        }.panelBackground(24).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .contain).accessibilityIdentifier("offline-show-" + show.id)
    }
    @ViewBuilder private func top(_ show: OfflineShow, anime: Anime) -> some View {
        let picture = GeometryReader { geometry in HomeWideArtwork(anime: anime, size: geometry.size) }.frame(height: 128)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.15), .init(color: Color(red: 0.04, green: 0.03, blue: 0.08).opacity(0.86), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(show.title).font(.title3.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text("\(show.countText), \(bytes(show.bytes))").font(.subheadline).opacity(0.86).lineLimit(1)
                }.foregroundStyle(.white).padding(.horizontal, 16).padding(.bottom, 13)
            }.contentShape(Rectangle())
        if let id = show.animeID { AnimeLink(id: id, preview: anime) { picture }.buttonStyle(.plain).accessibilityHint("Opens the show") } else { picture }
    }
    private func episode(_ item: OfflineDownload, of show: OfflineShow) -> some View {
        let named = item.episode == nil || show.repeats(item)
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.episode.map { "Episode \($0)" } ?? item.filename).font(.callout.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                if named && item.episode != nil { Text(item.filename).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                Text(note(item)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            if item.playsInApp {
                button("Play", symbol: "play.fill", accented: true) { playing = item }.accessibilityLabel("Play \(item.name)")
                round("square.and.arrow.up", label: "Open \(item.name) in another app") { sharing = item }
            } else { button("Open in…", symbol: "square.and.arrow.up") { sharing = item }.accessibilityLabel("Open \(item.name) in another app") }
            round("trash", label: "Delete \(item.name)") { confirming = .remove(item) }
        }
        .frame(minHeight: 60).contentShape(Rectangle())
        .contextMenu {
            if item.playsInApp { Button("Play", systemImage: "play.fill") { playing = item } }
            Button("Open in…", systemImage: "square.and.arrow.up") { sharing = item }
            Section(item.filename) { Button("Delete download", systemImage: "trash", role: .destructive) { confirming = .remove(item) } }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("offline-download-" + item.id.uuidString)
    }
    private func round(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary).frame(width: 42, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
    /// Its size, and how far it was watched.
    private func note(_ item: OfflineDownload) -> String {
        var parts = [bytes(item.received)]
        if let id = item.animeID, let episode = item.episode {
            let saved = playback.saved(animeID: id, episode: episode)
            if saved?.finished == true || (store.entry(for: id)?.progressValue ?? 0) >= episode { parts.append("watched") }
            else if let saved, saved.position > 30, saved.duration > saved.position {
                let left = max(1, Int(((saved.duration - saved.position) / 60).rounded()))
                parts.append(left == 1 ? "1 minute left" : "\(left) minutes left")
            }
        }
        if !item.playsInApp { parts.append(item.fileExtension.uppercased()) }
        return parts.joined(separator: " · ")
    }
    private func sizes(_ item: OfflineDownload) -> String {
        item.expected > 0 ? "\(bytes(item.received)) of \(bytes(item.expected))" : bytes(item.received)
    }
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
}

private struct DownloadBar: View {
    let fraction: Double
    let color: Color
    let height: CGFloat
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.18))
                Capsule().fill(color).frame(width: geometry.size.width * min(1, max(0, fraction)))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

/// The shows downloads belong to, for their pictures. What isn't in the
/// library is asked for once and kept, so it is there without a connection.
@MainActor final class DownloadShows: ObservableObject {
    static let shared = DownloadShows()
    @Published private(set) var revision = 0
    private var found: [Int: Anime] = [:]
    private var asked = Set<Int>()
    private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("download-shows.v1.json")
    private init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Anime].self, from: data) {
            found = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
    func known(_ id: Int, store: AppStore) -> Anime? { store.entry(for: id)?.media ?? found[id] }
    /// A title without a picture stands in for a show nobody knows.
    func anime(_ item: OfflineDownload, store: AppStore) -> Anime {
        if let id = item.animeID, let anime = known(id, store: store) { return anime }
        return Self.blank(id: item.animeID ?? -1 - abs(item.title.hashValue % 1_000_000), title: item.title)
    }
    func load(_ ids: [Int], store: AppStore) async {
        let missing = Set(ids).filter { known($0, store: store) == nil && !asked.contains($0) }
        guard !missing.isEmpty else { return }
        asked.formUnion(missing)
        guard let media = try? await store.aniList.media(ids: Array(missing)), !media.isEmpty else { asked.subtract(missing); return }
        for anime in media { found[anime.id] = anime }
        revision += 1
        let wanted = Set(ids), kept = found.values.filter { wanted.contains($0.id) }, file = file
        Task.detached(priority: .utility) { try? JSONEncoder().encode(Array(kept)).write(to: file, options: .atomic) }
    }
    private static func blank(id: Int, title: String) -> Anime {
        let record: [String: Any] = ["id": id, "title": ["english": title]]
        // Always valid: an ID and a title are all a show needs.
        return try! JSONDecoder().decode(Anime.self, from: JSONSerialization.data(withJSONObject: record))
    }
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
                PageLink { DownloadsView() } label: { Label("Manage downloads", systemImage: "arrow.down.circle") }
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
