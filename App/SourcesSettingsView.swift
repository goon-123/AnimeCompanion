import SwiftUI
import AnimeCore

struct SourcesSettingsView: View {
    @EnvironmentObject private var manga: MangaExtensionStore
    @State private var query = ""
    var body: some View {
        Form { SourcesSettingsRows(query: query) }
            .navigationTitle("Sources & playback").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Find a source or service")
            .accessibilityIdentifier("sources-settings").task { await manga.load() }
    }
}

struct SourcesSettingsRows: View {
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var seanime: SeanimeStore
    @EnvironmentObject private var manga: MangaExtensionStore
    var query = ""
    private func matches(_ text: String) -> Bool { query.isEmpty || text.localizedCaseInsensitiveContains(query) }
    var body: some View {
        Section("Watch") {
            if matches("Stremio AIOStreams add-ons manifests streaming") {
                NavigationLink { PlaybackSettingsView() } label: {
                    SettingsCategoryLabel(title: "Stremio & AIOStreams", detail: "\(playback.installations.count) add-ons · Install & configure", symbol: "puzzlepiece.extension", tint: Theme.accent)
                }.accessibilityIdentifier("playback-settings")
            }
            if matches("Seanime torrent extensions providers") {
                NavigationLink { SeanimeSettingsView() } label: {
                    SettingsCategoryLabel(title: "Torrent extensions", detail: "\(seanime.installations.count) installed · Seanime providers", symbol: "shippingbox", tint: .orange)
                }.accessibilityIdentifier("seanime-settings")
            }
            if matches("TorBox cloud files account") {
                NavigationLink { TorBoxSettingsView() } label: {
                    SettingsCategoryLabel(title: "TorBox", detail: seanime.hasTorBoxKey ? "Connected · Cloud files & account" : "Connect your cloud account", symbol: "cloud", tint: .teal)
                }.accessibilityIdentifier("settings-torbox")
            }
            if matches("VidHub Outplayer Infuse video player playback resume") {
                NavigationLink { PlayerSettingsView() } label: {
                    SettingsCategoryLabel(title: "Video player", detail: "\(playback.player.label) · Playback & resume", symbol: "play.rectangle", tint: .pink)
                }.accessibilityIdentifier("settings-player")
            }

        }
        Section("Read") {
            if matches("Manga manhwa webtoon source extensions Keiyoushi") {
                PageLink { MangaExtensionsView() } label: {
                    SettingsCategoryLabel(title: "Reading extensions", detail: "\(manga.state.installations.count) installed · Manga & webtoon sources", symbol: "book.closed", tint: .teal)
                }.accessibilityIdentifier("settings-manga-extensions")
            }
        }
    }
}

struct AppearanceSettingsView: View {
    var body: some View {
        Form {
            Section("Theme & colors") { ThemeSettingsControls() }
            Section {
                NavigationLink { HomeCustomizationView() } label: { Label("Home sections", systemImage: "house") }
                    .accessibilityIdentifier("settings-home-sections")
                PageLink { ExploreOptionsSettingsView() } label: { Label("Explore settings", systemImage: "rectangle.stack") }
                    .accessibilityIdentifier("settings-explore-design")
                NavigationLink { SeriesAppearanceSettingsView() } label: { Label("Anime series appearance", systemImage: "rectangle.on.rectangle") }
                    .accessibilityIdentifier("settings-series-appearance")
                NavigationLink { TabCustomizationView() } label: { Label("Navigation", systemImage: "rectangle.bottomthird.inset.filled") }
                    .accessibilityIdentifier("settings-bottom-tabs")
                if UIDevice.current.userInterfaceIdiom == .pad {
                    NavigationLink { TabletLayoutSettingsView() } label: { Label("iPad layout", systemImage: "sidebar.left") }
                        .accessibilityIdentifier("settings-ipad-layout")
                }
            } header: { Text("Make it yours") } footer: { Text("Your existing layouts, hidden tabs, sources and progress stay saved. Home and Explore layouts can also be adjusted from their own screens.") }
            CardTitlesSection()
        }.navigationTitle("Appearance & layout").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("appearance-settings")
    }
}
