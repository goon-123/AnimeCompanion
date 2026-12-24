import SwiftUI
import AnimeCore

struct MangaBakaSourceLinkSection: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.stackNavigator) private var navigator
    @EnvironmentObject private var reading: MangaReadingStore
    let series: MangaBakaSeries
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
                Group {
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

/// The source a linked series reads from: tap it to compare, switch, find or
/// link sources; the menu changes or removes the link itself.
struct LinkedSourceCard: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    let series: MangaBakaSeries
    let target: MangaSourceLinkTarget
    let title: MangaTitleReference
    let chapters: [SourceMangaChapter]
    @ObservedObject var loader: LinkedSourcesLoader
    let openSources: () -> Void
    @State private var removing = false

    var body: some View {
        let set = SeriesSourceSet(titleID: title.id, title: title, chapters: chapters, reading: reading,
                                  showMature: contentPreferences.mangaBakaContent.allowsMatureSources)
        let hint = set.hint(for: title.id)
        HStack(spacing: 6) {
            Button(action: openSources) {
                HStack(spacing: 16) {
                    MangaCover(title: title, width: 54).frame(width: 54, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(alignment: .bottomTrailing) {
                            SourceIcon(source: title.source, size: 24)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.35))).offset(x: 7, y: 7)
                        }.padding(.bottom, 4)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Reading from").font(.caption.weight(.semibold)).foregroundStyle(LinkStyle.tint)
                            .textCase(.uppercase).tracking(0.5)
                        HStack(spacing: 6) {
                            Text(title.source.name).font(.headline).lineLimit(1)
                            SourceCount(count: set.sources.count)
                            if loader.busy { ProgressView().controlSize(.mini) }
                            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        }
                        Text(hint.notable ? hint.text : title.manga.title).font(.subheadline)
                            .foregroundStyle(hint.notable ? MangaStyle.accent : .secondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }.foregroundStyle(.primary).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .modifier(SourceMenuDescription(name: title.source.name, count: set.sources.count, hint: hint.text))
            Menu {
                Button("Compare and switch sources", systemImage: "square.3.layers.3d", action: openSources)
                Button("Change source", systemImage: "arrow.triangle.swap") { navigator?.findReadingSource(for: series, linkingTo: target) }
                    .accessibilityIdentifier("manga-change-source-link")
                NavigationLink(value: MangaTitleRoute(title: title, linkingTo: target)) {
                    Label("Open \(title.source.name) page", systemImage: "book")
                }
                Divider()
                Button("Remove link", systemImage: "link.badge.minus", role: .destructive) { removing = true }
                    .accessibilityIdentifier("manga-remove-source-link")
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                    .frame(width: 36, height: 36).background(.primary.opacity(0.08), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Linked source options").accessibilityIdentifier("manga-linked-source-options")
        }
        .padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(LinkStyle.tint.opacity(0.22), lineWidth: 1))
        .task(id: set.group?.members ?? []) { await loader.checkOthers(than: title, in: set, extensions: extensions, reading: reading) }
        .confirmationDialog("Remove linked reading source?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove link", role: .destructive) { Task { await links.setSource(nil, for: target) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your saved manga and chapter history are kept. You can link another source later.") }
    }
}

/// Offered on a source page that was opened to find a source for a MangaBaka
/// entry: use this one. Nothing shows once it's linked.
struct MangaSourceLinkControl: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    let title: MangaTitleReference
    let requestedTarget: MangaSourceLinkTarget?
    var chapters: [SourceMangaChapter] = []
    @State private var chosen: MangaSourceLinkTarget?
    @State private var choosing = false
    @State private var saving = false
    @State private var request: SeriesSaveRequest?
    /// Set when the picker linked a series, to save it once the picker closes.
    @State private var savePending: MangaBakaLinkChoice?
    /// The entry to offer, unless this series already has it.
    private var target: MangaSourceLinkTarget? {
        guard account.connected, let accountID = account.profile?.id,
              let value = chosen ?? requestedTarget, value.accountID == accountID else { return nil }
        if let link = links.link(for: value), reading.memberIDs(of: title.id).contains(link.title.id) { return nil }
        return value
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let target { offer(target, current: links.link(for: target)) }
            if let error = links.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(target == nil ? 0 : 14)
        .background(target == nil ? Color.clear : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityIdentifier("manga-library-link-control")
        .task { await links.load() }
        .sheet(isPresented: $choosing, onDismiss: {
            guard let choice = savePending else { return }
            savePending = nil
            Task { await finish(choice) }
        }) {
            AppNavigationStack { MangaBakaLinkSheet(title: title) { chosen = $0.target; savePending = $0 } }
        }
        .seriesSaveSheet($request)
    }
    @ViewBuilder private func offer(_ target: MangaSourceLinkTarget, current: MangaSourceLink?) -> some View {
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
                    if await links.setSource(title, for: target) { await finish(.init(target: target, saves: true, joins: nil)) }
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
    private func finish(_ choice: MangaBakaLinkChoice) async {
        request = await reading.finishLink(choice, title: title, chapters: chapters, extensions: extensions,
                                           showMature: contentPreferences.mangaBakaContent.allowsMatureSources)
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
