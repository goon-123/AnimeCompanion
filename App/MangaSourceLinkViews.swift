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
        navigator?.findReadingSource(for: series, linkingTo: target)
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
    @State private var savePending: MangaBakaLinkChoice?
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
                guard let choice = savePending else { return }
                savePending = nil
                Task { await finish(choice) }
            }) {
                AppNavigationStack { MangaBakaLinkSheet(title: title) { chosen = $0.target; savePending = $0 } }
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
                Button("Choose a different entry", systemImage: "rectangle.2.swap") { choosing = true }
                Button("Remove link", systemImage: "link.badge.minus", role: .destructive) { removing = target }
                    .disabled(saving || links.unreadable).accessibilityIdentifier("manga-source-remove-library-link")
            } label: { Label("Link options", systemImage: "link") }
                .accessibilityIdentifier("manga-link-options")
        }.font(.subheadline.weight(.medium)).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
    }
    @ViewBuilder private func offer(_ target: MangaSourceLinkTarget, current: MangaSourceLink?) -> some View {
        Divider()
        Text(target.title).font(.subheadline.bold()).lineLimit(2)
        if let current { Text("Linked to " + current.title.source.name + " now").font(.caption).foregroundStyle(.secondary) }
        if let current {
            Button {
                saving = true
                Task { await finish(.init(target: target, saves: true, joins: current.title)); saving = false }
            } label: { Label("Add beside \(current.title.source.name)", systemImage: "square.3.layers.3d").font(.subheadline.weight(.semibold)) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(MangaStyle.accent).foregroundStyle(Theme.onAccent)
                .disabled(saving || links.loading || links.unreadable).accessibilityIdentifier("manga-link-source-alongside")
        }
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
    private func finish(_ choice: MangaBakaLinkChoice) async {
        if let other = choice.joins {
            // Both sources need a record to become one series.
            if reading.record(other.id) == nil { await reading.save(other, saved: true, chapters: [], confirmed: true) }
            if reading.record(title.id)?.saved != true { await reading.save(title, chapters: chapters, in: reading.startingCategories(for: title.id), confirmed: true) }
            await reading.link([other.id, title.id])
        } else if choice.saves { await saveLinked() }
    }
    private func saveLinked() async {
        let cover = await CoverFingerprints.ofShownCover(title, extensions: extensions)
        request = await reading.beginSave(title, chapters: chapters, cover: cover,
                                          showMature: contentPreferences.mangaBakaContent.allowsMatureSources, keepsSave: true)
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
                Button { navigator?.findReadingSource(for: series, linkingTo: target) } label: {
                    Label("Change linked source", systemImage: "link")
                }
            } else {
                Button { navigator?.findReadingSource(for: series, linkingTo: target) } label: {
                    Label("Find a reading source", systemImage: "magnifyingglass")
                }
            }
        }
    }
}
