import SwiftUI
import UIKit
import AnimeCore

/// One rendering path for every widget, whether it is placed on Home or Explore.
struct HomeWidgetContent: View {
    let section: HomeSection
    @Binding var saved: String
    var editing = false
    var refreshID = 0
    var activationID = 0
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @State private var settings = false
    @State private var customizingShortcuts = false
    private var preferences: HomePreferences { HomePreferences(saved: saved) }
    var body: some View {
        let preferences = self.preferences
        widget(preferences)
            .environment(\.homeWidgetLayout, preferences.layout(for: section))
            .environment(\.homeWidgetStyle, preferences.style(for: section))
            .appSettingsSheet(isPresented: $settings)
            .sheet(isPresented: $customizingShortcuts) {
                AppNavigationStack {
                    HomeShortcutCustomizationView(saved: $saved).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizingShortcuts = false } } }
                }
            }
    }
    @ViewBuilder private func widget(_ preferences: HomePreferences) -> some View {
        let limit = preferences.count(for: section)
        switch section {
        case .greeting: HomeGreeting()
        case .search: CompanionSearchLink().accessibilityIdentifier("home-search")
        case .featureLinks: HomeShortcutsWidget(shortcuts: preferences.shortcuts, labels: preferences.shortcutLabels) { customizingShortcuts = true }
        // Still on Explore layouts that had "Your companion" before it joined Quick access.
        case .shortcuts: HomeShortcutsWidget(shortcuts: HomeShortcut.companion, labels: true)
        case .welcome:
            if needsWelcome { welcome }
            else { HomeWidgetEmpty(symbol: "sparkles", title: "Welcome & setup", detail: "This widget appears when no library is connected.") }
        case .syncStatus: syncStatus
        case .weekly: AiringThisWeekView()
        case .news: HomeNewsSection(limit: limit, refreshID: refreshID)
        case .community: HomeCommunityWidget(limit: limit, refreshID: refreshID, activationID: activationID)
        case .trendingAnime: HomeTrendingAnimeWidget(refreshID: refreshID, activationID: activationID, limit: limit)
        case .trendingAnimePlain: HomeTrendingAnimeWidget(refreshID: refreshID, activationID: activationID, ranked: false, limit: limit)
        case .watching: HomeWatchingWidget(limit: limit)
        case .reading: HomeReadingWidget(limit: limit)
        case .newChapters: HomeNewChaptersWidget(limit: limit)
        case .airing: HomeUpNextWidget(limit: limit, skipsFirst: preferences.visible.contains(.nextEpisode))
        case .catchUp: HomeCatchUpWidget(limit: limit)
        case .today: HomeTodayWidget(limit: limit, refreshID: refreshID)
        case .activity: HomeActivityWidget()
        case .libraryStats, .planned, .randomPick: HomeLibraryWidget(section: section, limit: limit)
        case .savedNews: HomeSavedStoriesWidget(limit: limit)
        case .seasonCountdown, .nextSeason, .returningSeries, .tonightPick, .hallOfFame:
            HomeSeasonWidget(section: section, limit: limit, refreshID: refreshID, activationID: activationID)
        case .seasonSpotlight, .nextEpisode, .watchlistBanners:
            HomeBannerWidget(section: section, limit: limit, refreshID: refreshID, activationID: activationID)
        }
    }
    private var needsWelcome: Bool {
        !anime.isSignedIn && !books.connected && HomeRecentReading.records(reading: reading, extensions: extensions, preferences: anime, limit: 1).isEmpty
    }
    private var syncStatus: some View {
        let quiet = !anime.loadingLibrary && !books.loadingLibrary && anime.libraryError == nil && books.libraryError == nil && reading.error == nil
        return VStack(alignment: .leading, spacing: 10) {
            if anime.loadingLibrary { ProgressView("Syncing AniList…").font(.caption) }
            if let error = anime.libraryError, anime.isSignedIn {
                NoticeView(message: error) { Task { await anime.reloadLibrary() } }
            }
            if let error = reading.error { NoticeView(message: error) }
            if books.loadingLibrary {
                ProgressView("Syncing reading library…").font(.caption).accessibilityIdentifier("home-reading-sync")
            }
            if let error = books.libraryError, books.connected {
                NoticeView(message: error) { Task { await books.loadLibrary(state: nil, refresh: true) } }
            }
            if editing && quiet {
                HomeWidgetEmpty(symbol: "arrow.triangle.2.circlepath", title: "Library sync status", detail: "Loading and retry messages appear here when needed.")
            } else if quiet {
                Label("Libraries are up to date", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Make yourself at home").wideText(26).accessibilityAddTraits(.isHeader)
                Text("Connect a library to bring your watchlist and reading progress here. You can explore without an account.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button { settings = true } label: { SpotlightPill(title: "Connect a library") }.buttonStyle(.plain)
            SpotlightFootButton(title: "Explore", symbol: "safari") { navigation.open(.explore) }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("home-welcome")
    }
}

/// One line: a greeting for the time of day, and the date.
struct HomeGreeting: View {
    var body: some View {
        TimelineView(.everyMinute) { timeline in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Self.greeting(at: timeline.date)).font(.title2.weight(.bold)).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(timeline.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }.frame(minHeight: 32)
        }
    }
    static func greeting(at date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Good night"
        }
    }
}
