import SwiftUI
import AnimeCore

struct MangaBakaSourceLinkSection: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.stackNavigator) private var navigator
    @EnvironmentObject private var reading: MangaReadingStore
    let series: MangaBakaSeries
    var showsChapterList = false
    @State private var removing: MangaSourceLinkTarget?
    private var target: MangaSourceLinkTarget? { account.sourceLinkTarget(for: series) }
    private var link: MangaSourceLink? { target.flatMap { links.link(for: $0) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let target, let link {
                // A series linked across sources reads from the one the person chose.
                let source = reading.preferredTitle(for: link.title.id) ?? link.title
                let count = reading.linkedSources(of: link.title.id).count
                HStack(spacing: 14) {
                    MangaCover(title: source, width: 54).frame(width: 54, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(alignment: .bottomTrailing) {
                            LinkedMark(diameter: 22, tracking: account.tracking(memberIDs: reading.linkedSources(of: link.title.id).map(\.id) + [link.title.id],
                                                                                byTitle: links.linksByTitle)).offset(x: 7, y: 7)
                        }
                        .padding(.trailing, 4).padding(.bottom, 4)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Reading from").font(.caption.weight(.semibold)).foregroundStyle(LinkStyle.tint)
                            .textCase(.uppercase).tracking(0.5)
                        Text(source.source.name).font(.headline).lineLimit(1)
                        Text(count > 1 ? "\(count) linked sources" : source.manga.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Linked reading source, \(source.source.name), \(source.manga.title)")
                    .accessibilityIdentifier("manga-linked-source-name")
                    Spacer(minLength: 0)
                    Menu {
                        Button("Change source", systemImage: "arrow.triangle.swap") { find(target) }
                            .accessibilityIdentifier("manga-change-source-link")
                        NavigationLink(value: MangaTitleRoute(title: source, linkingTo: target)) {
                            Label("Open \(source.source.name) page", systemImage: "book")
                        }
                        Divider()
                        Button("Remove link", systemImage: "link.badge.minus", role: .destructive) { removing = target }
                            .accessibilityIdentifier("manga-remove-source-link")
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                            .frame(width: 36, height: 36).background(.white.opacity(0.08), in: Circle()).contentShape(Circle())
                    }.accessibilityLabel("Linked source options").accessibilityIdentifier("manga-linked-source-options")
                }
                if !showsChapterList {
                    NavigationLink(value: MangaTitleRoute(title: source, resume: true, linkingTo: target)) {
                        Label("Continue reading", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(LinkStyle.tint).foregroundStyle(.black)
                        .accessibilityIdentifier("manga-linked-source-continue")
                }
            } else if links.loading { ProgressView("Loading reading source…") }
            else {
                Button { find(target) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "link.badge.plus").font(.title3.weight(.semibold)).foregroundStyle(LinkStyle.tint)
                            .frame(width: 44, height: 44).background(LinkStyle.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Link a reading source").font(.headline)
                            Text("Pick this series in an installed source to read its chapters here").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("manga-find-source-link")
            }
            if let error = links.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }.padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(link == nil ? .clear : LinkStyle.tint.opacity(0.22), lineWidth: 1))
            .animation(.snappy(duration: 0.25), value: link?.title.id)
            .task { await links.load() }
            .confirmationDialog("Remove linked reading source?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                if let removing {
                    Button("Remove link", role: .destructive) { Task { await links.setSource(nil, for: removing) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Your saved manga and chapter history are kept. You can link another source later.") }
    }
    private func find(_ target: MangaSourceLinkTarget?) {
        navigator?.findReadingSource(titles: series.searchTitles, linkingTo: target)
    }
}

/// The MangaBaka link part of a source page's Sources & tracking card. A search
/// that started from a library entry shows its "use this source" button even
/// while the card is closed; everything else waits until it's opened.
struct MangaSourceLinkControl: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    let title: MangaTitleReference
    let requestedTarget: MangaSourceLinkTarget?
    var chapters: [SourceMangaChapter] = []
    let expanded: Bool
    @Binding var choosing: Bool
    @State private var chosen: MangaSourceLinkTarget?
    @State private var progressSettings = false
    @State private var saving = false
    @State private var removing: MangaSourceLinkTarget?
    @State private var request: SeriesSaveRequest?
    /// Set when the library picker linked a series, to save it once the picker closes.
    @State private var savePending = false
    /// This title and the sources linked with it.
    private var memberIDs: Set<String> { Set(reading.linkedSources(of: title.id).map(\.id) + [title.id]) }
    private var target: MangaSourceLinkTarget? {
        guard account.connected, let accountID = account.profile?.id else { return nil }
        if let value = chosen ?? requestedTarget, value.accountID == accountID { return value }
        let ids = memberIDs
        return links.state.links.values.filter { $0.library.accountID == accountID && ids.contains($0.title.id) }
            .max(by: { $0.updatedAt < $1.updatedAt })?.library
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let target {
                let current = links.link(for: target)
                if let current, memberIDs.contains(current.title.id) {
                    if expanded { linked(target, current: current) }
                } else {
                    offer(target, current: current)
                }
            }
            if let error = links.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("manga-library-link-control")
            .confirmationDialog("Remove this library link?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                if let removing {
                    Button("Remove link", role: .destructive) {
                        saving = true; Task { await links.setSource(nil, for: removing); saving = false }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Your saved series and reading progress are kept.") }
            .task { await links.load() }
            .sheet(isPresented: $progressSettings) {
                if let target, let link = links.link(for: target), link.title.id == title.id {
                    MangaProgressSettingsView(link: link, chapters: chapters).id(MangaProgressPolicy.consentKey(for: link))
                } else { Text("This source link changed. Reopen progress from your linked series.").padding() }
            }
            .sheet(isPresented: $choosing, onDismiss: {
                guard savePending else { return }
                savePending = false
                Task { await saveLinked() }
            }) {
                AppNavigationStack { MangaLibrarySourcePicker(title: title) { chosen = $0; savePending = true } }
            }
            .seriesSaveSheet($request)
    }
    /// The status rows below name the entry and its list state; these are its actions.
    @ViewBuilder private func linked(_ target: MangaSourceLinkTarget, current: MangaSourceLink) -> some View {
        Divider()
        if current.title.id != title.id {
            Text("Linked through \(current.title.source.name), another source of this series. MangaBaka progress is set up there.")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack(spacing: 8) {
            if current.title.id == title.id {
                Button("MangaBaka progress", systemImage: "arrow.triangle.2.circlepath") { progressSettings = true }
                    .accessibilityIdentifier("manga-linked-progress")
            }
            Spacer(minLength: 0)
            Menu {
                Button("Choose a different library entry", systemImage: "arrow.triangle.swap") { choosing = true }
                Button("Remove link", systemImage: "link.badge.minus", role: .destructive) { removing = target }
                    .disabled(saving || links.unreadable).accessibilityIdentifier("manga-source-remove-library-link")
            } label: { Label("Link options", systemImage: "link") }
                .accessibilityIdentifier("manga-link-options")
        }.font(.subheadline.weight(.medium)).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
    }
    @ViewBuilder private func offer(_ target: MangaSourceLinkTarget, current: MangaSourceLink?) -> some View {
        Divider()
        Text(target.title).font(.subheadline.bold()).lineLimit(2)
        if let current { Text("Current source: " + current.title.source.name).font(.caption).foregroundStyle(.secondary) }
        HStack(spacing: 10) {
            Button {
                saving = true
                Task {
                    if await links.setSource(title, for: target) { await saveLinked() }
                    saving = false
                }
            } label: {
                Label(saving ? "Saving link…" : current == nil ? "Use this reading source" : "Replace linked source", systemImage: "link.badge.plus")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(MangaStyle.accent).foregroundStyle(Theme.onAccent)
            .disabled(saving || links.loading || links.unreadable).accessibilityIdentifier("manga-link-source-to-entry")
            Button("Other entry…") { choosing = true }.font(.caption).accessibilityLabel("Choose a different library entry")
        }
    }
    /// A source linked to MangaBaka is saved too, asking first if it looks like a
    /// saved series. A new one is saved before its categories are asked for.
    private func saveLinked() async {
        let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
        request = await reading.beginSave(title, chapters: chapters, cover: cover,
                                          showMature: contentPreferences.mangaBakaContent.allowsMatureSources, keepsSave: true)
    }
}

private struct MangaLibrarySourcePicker: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.dismiss) private var dismiss
    let title: MangaTitleReference
    /// Called once the link is saved; the caller saves the series after the picker closes.
    let onLinked: (MangaSourceLinkTarget) -> Void
    @State private var query = ""
    @State private var saving = false
    @State private var signingIn = false
    @State private var catalog: [MangaBakaSeries] = []
    @State private var searchingCatalog = false
    @State private var catalogError: String?
    @State private var addError: String?
    @State private var adding: MangaBakaSeries?
    /// The source's own title until the person types a search.
    private var catalogQuery: String {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? title.manga.title : text
    }
    private var libraryIDs: Set<Int> { Set(account.library.compactMap { $0.series?.id ?? $0.seriesID }) }
    private var series: [MangaBakaSeries] {
        let needle = query.isEmpty ? title.manga.title : query
        return account.library.compactMap(\.series).filter {
            $0.type != "novel" && $0.isVisible(contentFilter: preferences.mangaBakaContent) &&
            (query.isEmpty || $0.searchTitles.contains { $0.localizedCaseInsensitiveContains(query) })
        }.sorted {
            // Titles resembling the source title come first while no search is typed.
            let a = $0.searchTitles.contains { $0.localizedCaseInsensitiveContains(needle) || needle.localizedCaseInsensitiveContains($0) }
            let b = $1.searchTitles.contains { $0.localizedCaseInsensitiveContains(needle) || needle.localizedCaseInsensitiveContains($0) }
            if a != b { return a }
            return $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
        }
    }
    var body: some View {
        List {
            Section {
                Text(title.manga.title).font(.headline)
                Text("Pick the matching MangaBaka series. If it isn’t in your library yet, it is added and linked to " + title.source.name + ".")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !account.connected {
                Section { Button("Connect MangaBaka") { signingIn = true } }
            } else {
                catalogSection
                Section("Already in My Library") {
                    ForEach(series) { series in
                        Button { save(series) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(series.displayTitle).foregroundStyle(.primary)
                                if let target = account.sourceLinkTarget(for: series), let link = links.link(for: target) {
                                    Text("Linked: " + link.title.source.name + " · Tap to replace").font(.caption).foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 5)
                        }.disabled(saving || links.unreadable || account.profile == nil)
                            .accessibilityIdentifier("manga-link-library-entry-\(series.id)")
                    }
                    if account.loadingLibrary { ProgressView("Loading your library…") }
                    else if series.isEmpty { Text("No matching manga in your library yet. Choose a MangaBaka result above to add it.").foregroundStyle(.secondary) }
                    AutomaticPageFooter(cursor: account.library.count, ready: account.hasMoreLibrary && !account.loadingLibrary && account.libraryError == nil) {
                        await loadLibrary()
                    }.id(account.connectionID)
                }
                if let error = account.libraryError { Section { Text(error); Button("Retry library") { Task { await loadLibrary(refresh: true) } } } }
                if let error = addError ?? links.error { Section { Text(error).foregroundStyle(.orange) } }
            }
        }.navigationTitle("Link reading source").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search MangaBaka")
            .refreshable { await loadLibrary(refresh: true); await searchCatalog(catalogQuery, debounce: false) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) } }
            .task(id: account.connectionID) { await links.load(); await loadLibrary() }
            .task(id: catalogQuery + "|" + account.connectionID.uuidString) {
                guard account.connected else { return }
                await searchCatalog(catalogQuery, debounce: !query.isEmpty)
            }
            .confirmationDialog(adding.map { "Add “\($0.displayTitle)” to My Library" } ?? "Add to My Library",
                                isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } }), titleVisibility: .visible) {
                if let series = adding {
                    ForEach([MangaBakaReadingStatus.reading, .planToRead, .completed, .paused, .rereading], id: \.self) { status in
                        Button(status.label) { add(series, status: status) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Choose a reading status. The entry is saved as private on MangaBaka and this source is linked to it.") }
            .sheet(isPresented: $signingIn) {
                AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { signingIn = false } } } }
            }
    }
    @ViewBuilder private var catalogSection: some View {
        Section {
            ForEach(catalog) { series in
                let inLibrary = libraryIDs.contains(series.id) || account.entries[series.id] != nil
                Button { if inLibrary { save(series) } else { adding = series } } label: {
                    HStack(spacing: 12) {
                        MangaBakaCover(series: series, width: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(series.displayTitle).foregroundStyle(.primary).lineLimit(2)
                            Text(details(series)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            if inLibrary {
                                Label("In My Library · Tap to link", systemImage: "checkmark.circle.fill").font(.caption2).foregroundStyle(.mint)
                            } else {
                                Label("Add to My Library and link", systemImage: "plus.circle").font(.caption2).foregroundStyle(MangaStyle.accent)
                            }
                        }
                        Spacer(minLength: 0)
                    }.padding(.vertical, 3).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .disabled(saving || links.unreadable || account.profile == nil || account.saving.contains(series.id))
                    .accessibilityIdentifier("manga-link-catalog-\(series.id)")
            }
            if searchingCatalog { ProgressView("Searching MangaBaka…") }
            else if let catalogError {
                Text(catalogError).font(.caption).foregroundStyle(.orange)
                Button("Retry search") { Task { await searchCatalog(catalogQuery, debounce: false) } }
            } else if catalog.isEmpty { Text("No MangaBaka results for “\(catalogQuery)”. Try another title.").foregroundStyle(.secondary) }
            if saving { ProgressView("Adding and linking…") }
        } header: {
            Text(query.isEmpty ? "MangaBaka matches" : "MangaBaka results")
        }
    }
    private func details(_ series: MangaBakaSeries) -> String {
        var parts = [series.type.capitalized]
        if let year = series.year { parts.append(String(year)) }
        if let author = series.authors.first { parts.append(author) }
        return parts.joined(separator: " · ")
    }
    private func searchCatalog(_ text: String, debounce: Bool) async {
        if debounce {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
        }
        searchingCatalog = true; catalogError = nil
        defer { if !Task.isCancelled { searchingCatalog = false } }
        do {
            let page = try await account.api.browse(MangaBakaQuery(text: text), page: 1, limit: 20,
                                                    contentFilter: preferences.mangaBakaContent)
            try Task.checkCancellation()
            catalog = page.items.filter { $0.type != "novel" && $0.isVisible(contentFilter: preferences.mangaBakaContent) }
        } catch is CancellationError {} catch {
            guard !Task.isCancelled else { return }
            catalog = []; catalogError = error.localizedDescription
        }
    }
    private func loadLibrary(refresh: Bool = false) async {
        await account.loadSourceLinkingLibrary(refresh: refresh)
    }
    /// Adds the series to the MangaBaka library unless it is already there, then links this source.
    private func add(_ series: MangaBakaSeries, status: MangaBakaReadingStatus) {
        let connection = account.connectionID
        saving = true; addError = nil
        Task {
            do {
                let existing = try await account.loadEntry(series)
                if existing == nil {
                    let update = try MangaBakaLibraryUpdate(state: status.rawValue, chapter: nil, volume: nil,
                                                            rating: nil, note: nil, isPrivate: true)
                    try await account.save(series, update: update, existing: false, expectedConnection: connection)
                }
            } catch is CancellationError { saving = false; return }
            catch { saving = false; addError = error.localizedDescription; return }
            saving = false
            guard connection == account.connectionID else { return }
            save(series)
            Task { await account.loadSourceLinkingLibrary(refresh: true) }
        }
    }
    private func save(_ series: MangaBakaSeries) {
        guard let target = account.sourceLinkTarget(for: series) else { return }
        let connection = account.connectionID
        saving = true
        Task {
            let saved = await links.setSource(title, for: target)
            saving = false
            guard saved, connection == account.connectionID else { return }
            onLinked(target); dismiss()
        }
    }
}

struct MangaSourceLinkBadge: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    let series: MangaBakaSeries
    var body: some View {
        if let target = account.sourceLinkTarget(for: series), let link = links.link(for: target) {
            LinkedPill(text: link.title.source.name, compact: true)
                .accessibilityLabel("Linked to \(link.title.source.name)")
        }
    }
}

struct MangaLibrarySourceMenu: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.stackNavigator) private var navigator
    let series: MangaBakaSeries
    var body: some View {
        if series.type != "novel", let target = account.sourceLinkTarget(for: series) {
            if let link = links.link(for: target) {
                Button { navigator?.open(LinkedMangaRoute(link: link)) } label: { Label("Continue reading", systemImage: "play.fill") }
                Button { navigator?.findReadingSource(titles: series.searchTitles, linkingTo: target) } label: {
                    Label("Change linked source", systemImage: "link")
                }
            } else {
                Button { navigator?.findReadingSource(titles: series.searchTitles, linkingTo: target) } label: {
                    Label("Find a reading source", systemImage: "magnifyingglass")
                }
            }
        }
    }
}
