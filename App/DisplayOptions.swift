import SwiftUI
import UIKit
import AnimeCore

enum DisplayScope: String {
    case explore, library
    var title: String { self == .explore ? "Explore" : "My Library" }
}

/// Each tab has independent preferences; narrow windows only constrain rendering.
struct PosterPreferences: DynamicProperty {
    @AppStorage var listWidth: Double
    @AppStorage var gridWidth: Double
    @AppStorage var shelfWidth: Double
    @AppStorage var columns: Int
    @AppStorage("library.shared.grid.minimum.v1") var libraryGridMinimum = 140.0
    @AppStorage var featuredHeight: Double
    @AppStorage("explore.poster.fillScreen") var fillFeaturedScreen = true
    @AppStorage("explore.poster.balanced") var balancedFeatured = false
    let scope: DisplayScope

    init(_ scope: DisplayScope) {
        self.scope = scope
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let listKey = "\(scope.rawValue).poster.list"
        let listDefault = PosterLayout.defaultListWidth(isTablet: pad)
        let migrationKey = listKey + ".fullHeight.v1"
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: migrationKey) {
            let legacyDefault: Double = pad ? 140 : (scope == .library ? 76 : 90)
            // Upgrade the old thumbnail default once; retain other custom sizes.
            if let saved = defaults.object(forKey: listKey) as? NSNumber, saved.doubleValue == legacyDefault {
                defaults.set(listDefault, forKey: listKey)
            }
            defaults.set(true, forKey: migrationKey)
        }
        _listWidth = AppStorage(wrappedValue: listDefault, listKey)
        _gridWidth = AppStorage(wrappedValue: pad ? 360 : 280, "\(scope.rawValue).poster.grid")
        _shelfWidth = AppStorage(wrappedValue: pad ? 150 : 110, "\(scope.rawValue).poster.shelf")
        _featuredHeight = AppStorage(wrappedValue: pad ? 700 : 620, "\(scope.rawValue).poster.featured")
        // Preserve the previously saved library density.
        _columns = AppStorage(wrappedValue: pad ? 4 : 2, scope == .library ? "library.columns" : "discovery.columns")
    }

    var preferredColumns: Int { min(8, max(1, columns)) }
    var gridPosterWidth: CGFloat { CGFloat(min(480, max(120, gridWidth))) }
    func listPosterWidth(in width: CGFloat) -> CGFloat {
        CGFloat(PosterLayout.listWidth(preferred: listWidth, availableWidth: Double(width)))
    }
    func fittingColumns(in width: CGFloat, accessible: Bool = false, split: Bool = false) -> Int {
        PosterLayout.columns(requested: preferredColumns, availableWidth: Double(width), minimumWidth: accessible || split ? 160 : 80)
    }
    func reset() {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        listWidth = PosterLayout.defaultListWidth(isTablet: pad)
        gridWidth = pad ? 360 : 280; shelfWidth = pad ? 150 : 110
        columns = pad ? 4 : 2
        libraryGridMinimum = 140
        SeriesGridDensity.resetAll(SeriesCollection.allCases.filter { $0.isLibrary == (scope == .library) })
        featuredHeight = pad ? 700 : 620
        if scope == .explore { fillFeaturedScreen = true; balancedFeatured = false }
    }
}

struct DisplayOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    private var preferences: PosterPreferences
    init(scope: DisplayScope) { preferences = PosterPreferences(scope) }

    var body: some View {
        AppNavigationStack {
            Form {
                Section {
                    Text("Customize \(preferences.scope.title). Changes are saved automatically on this device, separately from the other tab.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("List view") {
                    sizeControl("List poster width", value: preferences.$listWidth, range: 60...240, key: "list-size")
                    Text("Larger covers leave less room for text. Narrow windows keep enough space to read episode and dub information.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    LibraryGridSettings(regular: UIDevice.current.userInterfaceIdiom == .pad,
                                        collections: SeriesCollection.allCases.filter { $0.isLibrary == (preferences.scope == .library) })
                } header: {
                    Text("Titles per row")
                } footer: {
                    Text("Each page remembers its own choice, separately for phone-width and iPad-width windows. You can also pinch a grid, or use the grid button beside Grid and List. Narrow windows never shrink covers below a readable size.")
                }
                CardTitlesSection()
                Section("Grid view") {
                    sizeControl("Grid cover size", value: preferences.$libraryGridMinimum, range: 100...260, key: "grid-size")
                    Text("Used by pages set to Automatic, here and in My Library. Larger sizes fit fewer titles per row.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if preferences.scope == .explore {
                    // Explore has no picture on iPhone.
                    if !PhoneDesign.isOn {
                        Section("Picture on top") {
                            Toggle("Size to this window", isOn: preferences.$fillFeaturedScreen)
                                .accessibilityIdentifier("explore-featured-fill-screen")
                            Toggle("Shorter picture", isOn: preferences.$balancedFeatured)
                                .disabled(!preferences.fillFeaturedScreen)
                                .accessibilityIdentifier("explore-featured-balanced")
                            sizeControl("Picture height", value: preferences.$featuredHeight, range: 400...950, key: "featured-size")
                                .disabled(preferences.fillFeaturedScreen)
                            Text("A shorter picture leaves more room for what is below it. Turn off Size to this window to set the height yourself.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section("Rows of covers") {
                        sizeControl("Cover width", value: preferences.$shelfWidth, range: 100...360, key: "shelf-size")
                        Text(PhoneDesign.isOn ? "Applies to Trending, Last season, Top anime of all time and the manga lists." : "Applies to Trending, Last season and Top anime of all time.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Reset \(preferences.scope.title) display sizes") { preferences.reset() }
                        .accessibilityIdentifier("\(preferences.scope.rawValue)-display-reset")
                }
            }.navigationTitle("Display options").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
    private func sizeControl(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, key: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(title); Spacer(); Text("\(Int(value.wrappedValue)) pt").monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: 10).accessibilityLabel(title)
                .accessibilityValue("\(Int(value.wrappedValue)) points")
                .accessibilityIdentifier("\(preferences.scope.rawValue)-\(key)")
        }.padding(.vertical, 5)
    }
}

/// Where grids put titles, chosen by tapping the sample card that looks right.
/// One choice for every grid, so it's in Appearance & layout as well as each
/// tab's Display options.
struct CardTitlesSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var titles = SeriesTitleStyle()
    init() {}
    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                ForEach(SeriesTitlePlacement.allCases, id: \.self) { choice($0) }
            }
            .frame(maxWidth: 420).frame(maxWidth: .infinity).padding(.vertical, 8)
            .accessibilityElement(children: .contain).accessibilityIdentifier("card-title-placement")
            .settingsAnchor(.cardTitles)
        } header: { Text("Series title placement") } footer: {
            Text("Changes every grid right away: My Library, Explore, sources, search, discovery feeds and stacks.")
        }
    }
    private func choice(_ placement: SeriesTitlePlacement) -> some View {
        let selected = titles.placement == placement
        return Button {
            withAnimation(AppMotion.content(reduceMotion)) { titles.binding.wrappedValue = placement }
        } label: {
            VStack(spacing: 10) {
                SeriesTitlePlacementPreview(placement: placement)
                    .padding(8)
                    .background(selected ? Theme.accent.opacity(0.14) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: selected ? 2.5 : 1))
                Label(placement.title, systemImage: selected ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline.weight(selected ? .semibold : .regular)).foregroundStyle(selected ? Theme.accent : Color.secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(placement.title).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("card-title-" + placement.rawValue)
    }
}

/// A sample card with its title in one place, drawn with the real card pieces.
private struct SeriesTitlePlacementPreview: View {
    let placement: SeriesTitlePlacement
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeriesCardCover {
                LinearGradient(colors: [.teal, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay { Image(systemName: "book.closed.fill").font(.largeTitle).foregroundStyle(.white.opacity(0.35)) }
            }
            .overlay { SeriesScoreBadge(score: 82) }
            .overlay { SeriesCoverProgress(value: 0.4) }
            SeriesCardInfo(title: "The Glass Harbor") { _ in Text("Reading · Ch. 12").font(.caption).foregroundStyle(.secondary) }
        }
        .seriesCardChrome(placement: placement)
        .environment(\.libraryCardWidth, 140)
        .frame(maxWidth: 160)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Keep long-form text readable without stretching it across a landscape iPad.
    func readableContent(width: CGFloat = 940) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}
