import SwiftUI
import UIKit
import AnimeCore

/// A Settings page, and the row to point out on it when search opened it.
struct SettingsRoute: Hashable {
    let page: SettingsPage
    var anchor: SettingsAnchor? = nil
}

private struct SettingsHighlightKey: EnvironmentKey { static let defaultValue: SettingsAnchor? = nil }
extension EnvironmentValues {
    /// The row a search result pointed at, for a moment after its page opens.
    var settingsHighlight: SettingsAnchor? {
        get { self[SettingsHighlightKey.self] }
        set { self[SettingsHighlightKey.self] = newValue }
    }
}

private struct SettingsAnchorRow: ViewModifier {
    @Environment(\.settingsHighlight) private var highlight
    let anchor: SettingsAnchor
    /// What stands behind the row otherwise. Nil is the list's own.
    var ground: Color? = nil
    func body(content: Content) -> some View {
        let on = highlight == anchor
        content.id(anchor)
            .listRowBackground(on ? AnyView(Theme.surface.overlay(Theme.accent.opacity(0.28))) : ground.map { AnyView($0) })
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}
extension View {
    /// Marks a settings row that search can scroll to and highlight.
    func settingsAnchor(_ anchor: SettingsAnchor, ground: Color? = nil) -> some View { modifier(SettingsAnchorRow(anchor: anchor, ground: ground)) }
    /// For one row of several made in a loop.
    @ViewBuilder func settingsAnchor(_ anchor: SettingsAnchor, when marks: Bool) -> some View {
        if marks { modifier(SettingsAnchorRow(anchor: anchor)) } else { self }
    }
}

/// Scrolls to the row search asked for once the page is in, and highlights it briefly.
struct SettingsHighlighter<Page: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let anchor: SettingsAnchor?
    @ViewBuilder let page: () -> Page
    @State private var shown: SettingsAnchor?
    @State private var done = false
    var body: some View {
        ScrollViewReader { proxy in
            page().environment(\.settingsHighlight, shown)
                .task {
                    guard let anchor, !done else { return }
                    // Lists can only scroll to a row after the page has laid out.
                    do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                    done = true
                    withAnimation(AppMotion.content(reduceMotion)) { proxy.scrollTo(anchor, anchor: .center); shown = anchor }
                    try? await Task.sleep(for: .seconds(2.5))
                    withAnimation(.easeOut(duration: 0.4)) { shown = nil }
                }
        }
    }
}

/// Settings found by name, description or another word for them. Tapping one
/// opens its page at that row.
struct SettingsSearchResults: View {
    let query: String
    var body: some View {
        let found = SettingsIndex.search(query, tablet: PhoneDesign.wide)
        List {
            ForEach(found) { item in
                NavigationLink(value: SettingsRoute(page: item.page, anchor: item.anchor)) {
                    HStack(spacing: 12) {
                        SettingsPageIcon(page: item.page.category ?? item.page)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(item.detail).font(.caption).foregroundStyle(.secondary)
                            if !item.path.isEmpty { Text(item.path).font(.caption2).foregroundStyle(.tertiary) }
                        }.padding(.vertical, 2)
                    }
                }.accessibilityIdentifier("settings-result-" + (item.anchor?.rawValue ?? item.page.rawValue))
            }
        }
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: query) } }
        .accessibilityIdentifier("settings-results")
    }
}

struct SettingsPageIcon: View {
    let page: SettingsPage
    var body: some View {
        Image(systemName: page.symbol).font(.body.weight(.semibold)).foregroundStyle(page.tint)
            .frame(width: 34, height: 34).background(page.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

extension SettingsPage {
    var symbol: String {
        switch self {
        case .appearance: return "paintpalette"
        case .reader: return "book"
        case .library: return "books.vertical"
        case .discovery: return "sparkles.rectangle.stack"
        case .sources: return "puzzlepiece.extension"
        case .storage: return "internaldrive"
        case .accounts: return "person.crop.circle"
        case .gridDensity: return "square.grid.3x3"
        case .seriesAppearance: return "rectangle.on.rectangle"
        case .navigation: return "rectangle.bottomthird.inset.filled"
        case .tabletLayout: return "ipad.and.iphone"
        case .pageDesigns: return "rectangle.3.group"
        case .libraryDefaults: return "list.bullet.rectangle"
        case .watchTracking: return "checkmark.circle"
        case .homeSections: return "house"
        case .explore: return "safari"
        case .content: return "line.3.horizontal.decrease.circle"
        case .community: return "bubble.left.and.bubble.right"
        case .downloads: return "arrow.down.circle"
        case .sync: return "icloud"
        case .importLibrary: return "tray.and.arrow.down"
        case .switchAccount: return "person.2.crop.square.stack"
        case .aniList: return "play.rectangle"
        case .mangaBaka: return "checklist"
        case .about: return "info.circle"
        default: return "gearshape"
        }
    }
    var tint: Color {
        switch self {
        case .reader, .library, .mangaBaka, .libraryDefaults: return .teal
        case .discovery, .content: return .orange
        case .storage, .sync, .aniList: return .blue
        case .watchTracking: return .green
        case .about: return .secondary
        default: return Theme.accent
        }
    }
}

/// Titles per row and cover size for every grid, with a sample that follows them.
struct GridDensitySettingsView: View {
    @AppStorage("library.shared.grid.minimum.v1") private var minimum = 140.0
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("Cover size"); Spacer(); Text("\(Int(minimum)) pt").monospacedDigit().foregroundStyle(.secondary) }
                    Slider(value: $minimum, in: 100...260, step: 10).accessibilityLabel("Cover size")
                        .accessibilityValue("\(Int(minimum)) points").accessibilityIdentifier("settings-grid-size")
                    GridDensityPreview(minimum: minimum)
                }.padding(.vertical, 5)
            } header: { Text("Automatic grids") } footer: { Text("Grids set to Automatic fit as many covers of this size as they can.") }
            Section {
                LibraryGridSettings(regular: PhoneDesign.wide)
            } header: { Text("Titles per row") } footer: { Text("Each page keeps its own choice. You can also pinch any grid.") }
        }.navigationTitle(SettingsPage.gridDensity.title).navigationBarTitleDisplayMode(.inline)
    }
}

/// One row of a grid at this cover size, drawn to scale.
private struct GridDensityPreview: View {
    let minimum: Double
    @State private var width: CGFloat = 0
    var body: some View {
        let spacing = 14.0
        // The page's margins are narrower than this row's.
        let count = max(1, Int((Double(width) + 40 + spacing) / (minimum + spacing)))
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accent.opacity(index.isMultiple(of: 2) ? 0.55 : 0.35), Theme.accent.opacity(0.15)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .aspectRatio(0.68, contentMode: .fit).frame(maxHeight: 190)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(.snappy(duration: 0.25), value: count)
        .accessibilityElement().accessibilityLabel("Preview, \(count) per row")
    }
}

/// Reader preferences outside the reader; the same ones its own settings change.
struct ReaderSettingsView: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @State private var preferences = WebtoonPreferences()
    @State private var loaded = false
    var body: some View {
        Form { WebtoonSettingsSections(preferences: $preferences) }
            .disabled(!loaded)
            .navigationTitle(SettingsPage.reader.title).navigationBarTitleDisplayMode(.inline)
            .task {
                guard !loaded else { return }
                await reading.load()
                preferences = reading.state.preferences
                loaded = true
            }
            // Sliders send many values; the last one is saved.
            .task(id: preferences) {
                guard loaded, preferences != reading.state.preferences else { return }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                await reading.preferences(preferences)
            }
            .onDisappear {
                guard loaded, preferences != reading.state.preferences else { return }
                let value = preferences
                Task { await reading.preferences(value) }
            }
            .accessibilityIdentifier("reader-settings")
    }
}

/// Downloads, backups, importing and what's cached on this device.
struct StorageSettingsView: View {
    @State private var clearing = false
    @State private var cleared = false
    var body: some View {
        Form {
            Section {
                PageLink { DownloadsSettingsView() } label: {
                    SettingsCategoryLabel(title: "Downloads", detail: "Offline videos and the dock shortcut", symbol: "arrow.down.circle", tint: Theme.accent)
                }.accessibilityIdentifier("settings-downloads")
            }
            Section {
                NavigationLink(value: SettingsRoute(page: .sync)) {
                    SettingsCategoryLabel(title: "Sync & backup", detail: "Daily backups, restore and other devices", symbol: "icloud", tint: .blue)
                }.accessibilityIdentifier("settings-device-sync")
                NavigationLink(value: SettingsRoute(page: .importLibrary)) {
                    SettingsCategoryLabel(title: "Import from Tachimanga", detail: "Library, progress and categories", symbol: "tray.and.arrow.down", tint: Theme.accent)
                }.accessibilityIdentifier("settings-library-import")
            }
            Section {
                Button(action: clear) {
                    HStack {
                        Label(cleared ? "Image cache cleared" : "Clear image cache", systemImage: cleared ? "checkmark" : "photo.stack")
                        Spacer()
                        if clearing { ProgressView() }
                    }
                }.disabled(clearing || cleared).settingsAnchor(.imageCache).accessibilityIdentifier("settings-clear-images")
            } header: { Text("Performance") } footer: {
                Text("Covers and pages you've viewed load again when needed. Covers of saved series, downloads and progress are kept.")
            }
        }.navigationTitle(SettingsPage.storage.title).navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("storage-settings")
    }
    private func clear() {
        clearing = true
        Task {
            URLCache.shared.removeAllCachedResponses()
            await ArtworkPipeline.shared.clearMemory()
            await MangaImagePipeline.shared.clearMemory()
            await MangaImagePipeline.covers.clearMemory()
            clearing = false; cleared = true
        }
    }
}
