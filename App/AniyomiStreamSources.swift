import SwiftUI
import AnimeCore

@MainActor
final class AniyomiStreamClient: ExtensionStreamClient {
    let store = UnifiedExtensionStore()
    func search(source: UnifiedExtensionSource, query: String) async throws -> ExtensionMediaPage {
        try await store.request("browse", source: source, arguments: ["mode": "search", "query": query, "page": 1])
    }
    func detail(source: UnifiedExtensionSource, media: ExtensionMedia) async throws -> ExtensionMedia {
        try await store.request("detail", source: source, arguments: ["media": media.payload.foundation])
    }
    func videos(source: UnifiedExtensionSource, episode: ExtensionEpisode) async throws -> [ExtensionVideo] {
        try await store.request("videos", source: source, arguments: ["episode": episode.payload.foundation])
    }
}

@MainActor
final class ExtensionStreamModel: ObservableObject {
    @Published private(set) var sources: [UnifiedExtensionSource] = []
    @Published private(set) var results: [String: ExtensionStreamResult] = [:]
    @Published private(set) var loading = false
    @Published private(set) var searched = false
    @Published private(set) var error: String?
    let client = AniyomiStreamClient()
    @Published private(set) var sourceError: String?
    private var task: Task<Void, Never>?
    private(set) var generation = UUID()
    func cancel(clear: Bool = false) {
        task?.cancel(); generation = UUID(); loading = false
        if clear { sources = []; results = [:]; searched = false; error = nil; sourceError = nil }
    }
    func search(anime: Anime, episode: Int, includeAdult: Bool) {
        cancel(clear: true)
        let attempt = generation
        loading = true
        task = Task {
            defer { if generation == attempt { loading = false; searched = true } }
            do {
                let snapshot: UnifiedExtensionSnapshot = try await client.store.runtime.call("snapshot")
                try Task.checkCancellation()
                guard generation == attempt else { return }
                sources = AniyomiSourceSelection.sources(in: snapshot.installed, includeAdult: includeAdult)
                sourceError = snapshot.managers.first { $0.id == AniyomiSourceSelection.managerID }?.error
                let installed = sources
                await withTaskGroup(of: ExtensionStreamResult?.self) { group in
                    var next = 0
                    func enqueue(_ source: UnifiedExtensionSource) {
                        group.addTask { [client] in
                            do { return try await ExtensionStreamLookup.resolve(source: source, anime: anime, episode: episode, client: client) }
                            catch is CancellationError { return nil }
                            catch { return .init(source: source, message: "This source could not complete the search. Retry or choose a title manually.") }
                        }
                    }
                    while next < min(2, installed.count) { enqueue(installed[next]); next += 1 }
                    for await result in group {
                        guard !Task.isCancelled, generation == attempt else { group.cancelAll(); break }
                        if let result { results[result.id] = result }
                        if next < installed.count { enqueue(installed[next]); next += 1 }
                    }
                }
            } catch is CancellationError {} catch {
                if generation == attempt { self.error = "Aniyomi sources could not load. Open Manage sources to check your installed sources, then reload." }
            }
        }
    }
    func accept(_ result: ExtensionStreamResult, generation attempt: UUID) {
        guard generation == attempt else { return }
        results[result.id] = result
    }
    var englishDirect: Int {
        results.values.flatMap(\.videos).filter { !$0.isMagnet && $0.canPlay && $0.audio.english }.count
    }
    var englishTorrents: Int { results.values.flatMap(\.videos).filter { $0.isMagnet && $0.audio.english }.count }
}

struct ExtensionStreamSources: View {
    @ObservedObject var model: ExtensionStreamModel
    @EnvironmentObject private var playback: PlaybackStore
    @ObservedObject private var runtime = AnymeXRuntime.shared
    let anime: Anime
    let episode: Int
    let restart: Bool
    let kind: String
    let query: String
    let audio: StreamAudioFilter
    let playableOnly: Bool
    let reload: () -> Void
    @State private var matching: UnifiedExtensionSource?
    @State private var managing = false
    @State private var opening = false
    @State private var playError: String?
    private func visible(_ videos: [ExtensionVideo], source: UnifiedExtensionSource) -> [Int] {
        videos.indices.filter { index in
            let video = videos[index]
            guard kind == "all" || (kind == "torrents" ? video.isMagnet : !video.isMagnet),
                  !playableOnly || video.canPlay, audio.includes(video.audio) else { return false }
            let text = [source.label, video.title ?? "", video.quality].joined(separator: " ")
            return query.isEmpty || text.localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StreamPickerHeading(title: "Aniyomi", count: model.sources.reduce(0) { $0 + visible(model.results[$1.id]?.videos ?? [], source: $1).count }, loading: model.loading)
                Spacer()
                Button { managing = true } label: { Image(systemName: "puzzlepiece.extension") }
                    .accessibilityLabel("Manage Aniyomi sources")
            }
            if let sourceError = model.sourceError { StreamPickerCard { Text(sourceError).font(.caption).foregroundStyle(.orange); Button("Retry Aniyomi", action: reload) } }
            if let error = model.error { StreamPickerCard { Text(error).font(.caption).foregroundStyle(.orange); Button("Retry Aniyomi", action: reload) } }
            if model.loading && model.sources.isEmpty { ProgressView("Loading installed Aniyomi sources…").font(.caption) }
            if model.searched && model.sources.isEmpty && model.error == nil {
                StreamPickerCard {
                    Text("Install an Aniyomi anime source to search this series and episode.").font(.caption).foregroundStyle(.secondary)
                    Button("Manage sources") { managing = true }
                }
            }
            ForEach(model.sources) { source in
                StreamPickerCard {
                    HStack { Text(source.label).font(.headline); Text(source.lang?.uppercased() ?? "").font(.caption).foregroundStyle(.secondary); Spacer(); if model.results[source.id] == nil && model.loading { ProgressView() } }
                    if let result = model.results[source.id] {
                        if let match = result.match { Text(match).font(.caption).foregroundStyle(MangaStyle.accent) }
                        if let message = result.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                        let indices = visible(result.videos, source: source)
                        if !result.videos.isEmpty && indices.isEmpty { Text("No extension streams match these filters.").font(.caption).foregroundStyle(.secondary) }
                        ForEach(indices, id: \.self) { index in
                            videoRow(result.videos[index], source: source)
                        }
                        Button("Choose title or episode") { matching = source }.font(.caption)
                    } else { Text("Searching this anime and episode…").font(.caption).foregroundStyle(.secondary) }
                }
            }
            if opening { ProgressView("Opening video…") }
            if let playError { Text(playError).font(.caption).foregroundStyle(.orange) }
        }.accessibilityIdentifier("aniyomi-stream-sources")
            .sheet(isPresented: $managing, onDismiss: reload) {
                AniyomiSourceManager(store: model.client.store)
            }
            .sheet(item: $matching) { source in
                ExtensionStreamMatchView(client: model.client, source: source, anime: anime, episode: episode) { result, attempt in
                    model.accept(result, generation: attempt); matching = nil
                } generation: { model.generation }
            }
            .fullScreenCover(isPresented: Binding(get: { !managing && runtime.showingPlayer }, set: { runtime.showingPlayer = $0 }), onDismiss: { runtime.stopVideo() }) { AnymeXPlayerContainer().ignoresSafeArea() }
            .sheet(item: Binding(get: { matching == nil && !managing ? runtime.website : nil }, set: { runtime.website = $0 }), onDismiss: { runtime.finishWebsite() }) { request in
                ExtensionWebsiteSessionView(request: request)
            }
    }
    @ViewBuilder private func videoRow(_ video: ExtensionVideo, source: UnifiedExtensionSource) -> some View {
        if video.isMagnet {
            ExtensionTorBoxVideo(video: video, title: anime.displayTitle, anime: anime, episode: episode, restart: restart)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text([video.title, video.quality].compactMap { $0 }.joined(separator: " · ")).font(.subheadline.weight(.semibold))
                PlaybackAudioBadge(audio: video.audio)
                if video.headers?.isEmpty == false { Text("Plays in the app with this source’s video headers.").font(.caption).foregroundStyle(.secondary) }
                Button { Task { await play(video, source: source) } } label: {
                    Label(video.headers?.isEmpty == false ? "Play here" : "Play in \(playback.player.label)", systemImage: "play.fill")
                }.disabled(opening || !video.canPlay)
                ForEach(Array((video.subtitles ?? []).enumerated()), id: \.offset) { _, subtitle in
                    if video.headers?.isEmpty != false, let url = StremioStream.networkURL(subtitle.file) {
                        Button("Play with \(subtitle.label ?? "selected") subtitles") { Task { await play(video, source: source, subtitle: url) } }.font(.caption).disabled(opening || !video.canPlay)
                    }
                }
                if !video.canPlay { Text("This source did not return a supported video URL.").font(.caption).foregroundStyle(.orange) }
            }.padding(.vertical, 8)
        }
    }
    private func play(_ video: ExtensionVideo, source: UnifiedExtensionSource, subtitle: URL? = nil) async {
        opening = true; playError = nil
        defer { opening = false }
        do {
            if video.headers?.isEmpty == false { try await runtime.playInline(video, title: "\(anime.displayTitle) · Episode \(episode)") }
            else { await playback.play(stream: try video.stream(sourceName: source.label), anime: anime, episode: episode,
                                       subtitle: subtitle ?? video.subtitles?.first.flatMap { StremioStream.networkURL($0.file) }, restart: restart) }
        } catch { playError = "The video could not open. Try another stream." }
    }
}

struct ExtensionTorBoxVideo: View {
    @EnvironmentObject private var seanime: SeanimeStore
    @EnvironmentObject private var playback: PlaybackStore
    let video: ExtensionVideo
    let title: String
    var anime: Anime? = nil
    var episode: Int = 1
    var restart = false
    @State private var torrent: TorBoxTorrent?
    @State private var job: TorBoxJob?
    @State private var busy = false
    @State private var error: String?
    private var torrentReference: SeanimeTorrent? {
        guard let data = try? JSONSerialization.data(withJSONObject: ["name": video.title ?? title, "magnetLink": video.url]) else { return nil }
        return try? JSONDecoder().decode(SeanimeTorrent.self, from: data)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(video.title ?? video.quality).font(.headline)
            if !seanime.hasTorBoxKey { NavigationLink("Connect TorBox") { TorBoxSettingsView() } }
            else {
                Button(job == nil ? "Check cached copy on TorBox" : "Refresh TorBox files") { Task { await resolve(cachedOnly: true) } }.disabled(busy)
                if job == nil { Button("Download with TorBox") { Task { await resolve(cachedOnly: false) } }.disabled(busy) }
            }
            if busy { ProgressView("Checking TorBox…") }
            if let torrent, torrent.ready {
                ForEach(torrent.videoFiles) { file in
                    Button(file.short_name ?? file.name) { Task {
                        do {
                            let account = seanime.revision
                            let url = try await seanime.torBox().download(torrent: torrent, fileID: file.id)
                            guard account == seanime.revision else { return }
                            let data = try JSONSerialization.data(withJSONObject: ["url": url.absoluteString, "name": "TorBox"])
                            let stream = try JSONDecoder().decode(StremioStream.self, from: data)
                            if let anime { await playback.play(stream: stream, anime: anime, episode: episode, subtitle: nil, restart: restart) }
                            else { await playback.playUntracked(stream: stream, title: title) }
                        } catch { self.error = error.localizedDescription }
                    } }
                }
            } else if job != nil { Text("TorBox is preparing this release. Refresh to check its files; the request is saved if you leave.").font(.caption).foregroundStyle(.secondary) }
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
        }.padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
            .task(id: seanime.revision) { job = torrentReference.flatMap { seanime.job(for: $0) }; torrent = nil; error = nil }
    }
    private func resolve(cachedOnly: Bool) async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let account = seanime.revision
            let client = try seanime.torBox()
            guard let reference = torrentReference, reference.magnet != nil else { throw TorBoxError.invalidTorrent }
            if job == nil {
                let submitted = try await client.add(magnet: video.url, cachedOnly: cachedOnly)
                guard account == seanime.revision else { return }
                guard seanime.recordJob(submitted, for: reference) else { throw ServiceError.message("The TorBox request could not be saved. Check your dashboard before retrying.") }
                job = submitted
            }
            if let job {
                let resolved = try await client.resolve(job)
                guard account == seanime.revision else { return }; torrent = resolved
            }
        } catch { self.error = error.localizedDescription }
    }
}


/// A single cancellable request owns search, details and episode selection.
private struct ExtensionStreamMatchView: View {
    let client: AniyomiStreamClient
    let source: UnifiedExtensionSource
    let anime: Anime
    let episode: Int
    let completion: (ExtensionStreamResult, UUID) -> Void
    let generation: () -> UUID
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var runtime = AnymeXRuntime.shared
    private enum Step { case search(String), detail(ExtensionMedia), videos(ExtensionEpisode) }
    @State private var step = Step.search("")
    @State private var requestID = UUID()
    @State private var query = ""
    @State private var media: [ExtensionMedia] = []
    @State private var detail: ExtensionMedia?
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        AppNavigationStack {
            List {
                Section { Text("Match \(anime.displayTitle) · Episode \(episode)").font(.subheadline) }
                if busy { ProgressView("Checking \(source.label)…") }
                if let error { Text(error).foregroundStyle(.orange) }
                if let detail {
                    Section(detail.title) {
                        Button("Choose another title") { self.detail = nil; begin(.search(query)) }
                        if !busy && detail.episodes.isEmpty { Text("This source returned no episodes.").foregroundStyle(.secondary) }
                        ForEach(Array(detail.episodes.enumerated()), id: \.offset) { _, item in
                            Button(item.label) { begin(.videos(item)) }.disabled(busy)
                        }
                    }
                } else {
                    ForEach(Array(media.enumerated()), id: \.offset) { _, item in
                        Button(item.title) { begin(.detail(item)) }.disabled(busy)
                    }
                    if !busy && media.isEmpty { Text("No matches. Try an English or romaji title.").foregroundStyle(.secondary) }
                }
            }.navigationTitle(source.label).navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, prompt: "Search this source")
                .onSubmit(of: .search) { detail = nil; begin(.search(query)) }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .onAppear { if query.isEmpty { query = anime.displayTitle } }
                .task(id: requestID) { await load() }
                .sheet(item: $runtime.website, onDismiss: { runtime.finishWebsite() }) { ExtensionWebsiteSessionView(request: $0) }
        }
    }
    private func begin(_ step: Step) { self.step = step; requestID = UUID() }
    private func load() async {
        let id = requestID, context = generation()
        busy = true; error = nil
        defer { if requestID == id { busy = false } }
        do {
            switch step {
            case .search(let text):
                let page = try await client.search(source: source, query: text.isEmpty ? anime.displayTitle : text)
                try Task.checkCancellation(); guard requestID == id else { return }; media = page.list
            case .detail(let item):
                let loaded = try await client.detail(source: source, media: item)
                try Task.checkCancellation(); guard requestID == id else { return }; detail = loaded
            case .videos(let item):
                let videos = try await client.videos(source: source, episode: item)
                try Task.checkCancellation(); guard requestID == id, generation() == context else { return }
                completion(.init(source: source, videos: videos, message: videos.isEmpty ? "This episode returned no videos." : nil,
                    match: "\(detail?.title ?? anime.displayTitle) · \(item.label)"), context)
            }
        } catch is CancellationError {} catch {
            if requestID == id && !Task.isCancelled { self.error = "This source could not complete the request. Retry the search or choose another title." }
        }
    }
}
