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
            if matches("Safari VidHub extension website videos") {
                NavigationLink { SafariVideoSettingsView() } label: {
                    SettingsCategoryLabel(title: "Safari → VidHub", detail: "Play videos from websites", symbol: "safari", tint: .blue)
                }.accessibilityIdentifier("settings-safari-vidhub")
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
            CardTitlesSection()
            Section("Layout") {
                row(.gridDensity, "Titles per row and cover size", id: "settings-grid-density")
                row(.navigation, "Tabs in the dock and their order", id: "settings-bottom-tabs")
                row(.tabletLayout, PhoneDesign.onTablet ? "iPhone or iPad pages, and navigation" : "iPhone or iPad pages", id: "settings-ipad-layout")
                row(.pageDesigns, "Source page, season tiles, Home picture", id: "settings-page-designs")
                row(.seriesAppearance, "How anime pages look", id: "settings-series-appearance")
            }
            Section("Theme & colors") { ThemeSettingsControls().settingsAnchor(.theme) }
        }.navigationTitle("Appearance & layout").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("appearance-settings")
    }
    private func row(_ page: SettingsPage, _ detail: String, id: String) -> some View {
        NavigationLink(value: SettingsRoute(page: page)) {
            SettingsCategoryLabel(title: page.title, detail: detail, symbol: page.symbol, tint: page.tint)
        }.accessibilityIdentifier(id)
    }
}
