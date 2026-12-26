import SwiftUI
import UIKit
import AnimeCore

// The one grid, layout control and card system every series collection uses:
// My Library, Saved series, Explore, Discovery, feeds, sources, search and Stacks.

// MARK: Preferences

/// Copies older layout settings into each collection's own keys, once per launch.
enum SeriesLayoutDefaults {
    static let phone: Bool = { UIDevice.current.userInterfaceIdiom == .phone }()
    /// iPhone's anime lists are covers unless the person picks the list there.
    /// Its choice stays on the phone: the other one is shared with iPad.
    static let phoneAnimeKey = "phone.animeBrowse.layout.v1"
    static let prepared: Void = {
        let defaults = UserDefaults.standard
        // The Anime tab's old “per row” menu saved a count its grid never used.
        let flag = "library.grid.migrated.v1"
        if !defaults.bool(forKey: flag) {
            defaults.set(true, forKey: flag)
            if let old = defaults.object(forKey: "library.columns") as? Int, old > 0 {
                let pad = UIDevice.current.userInterfaceIdiom == .pad
                defaults.set(min(old, SeriesGridLayout.maximumCount), forKey: SeriesCollection.libraryAnime.columnsKey(regular: pad))
            }
        }
        // Anime Explore's “See all” used one count for every window.
        let explore = "collections.animeBrowse.migrated.v1"
        if !defaults.bool(forKey: explore) {
            defaults.set(true, forKey: explore)
            if let old = defaults.object(forKey: "discovery.columns") as? Int, old > 0 {
                let pad = UIDevice.current.userInterfaceIdiom == .pad
                let key = SeriesCollection.animeBrowse.columnsKey(regular: pad)
                if defaults.object(forKey: key) == nil { defaults.set(min(old, SeriesGridLayout.maximumCount), forKey: key) }
            }
        }
        SeriesCollection.migrate(defaults)
    }()
}

/// Grid or list for one collection, remembered across launches.
struct SeriesLayoutChoice: DynamicProperty {
    @AppStorage private var value: String
    let collection: SeriesCollection
    private let standard: SeriesLayoutMode
    init(_ collection: SeriesCollection) {
        _ = SeriesLayoutDefaults.prepared
        self.collection = collection
        let phone = collection == .animeBrowse && SeriesLayoutDefaults.phone
        standard = phone ? .grid : collection.defaultLayout
        _value = AppStorage(wrappedValue: standard.rawValue, phone ? SeriesLayoutDefaults.phoneAnimeKey : collection.layoutKey)
    }
    var mode: SeriesLayoutMode {
        get { SeriesLayoutMode(rawValue: value) ?? standard }
        nonmutating set { value = newValue.rawValue }
    }
    var isGrid: Bool { mode == .grid }
    var binding: Binding<SeriesLayoutMode> { Binding(get: { mode }, set: { mode = $0 }) }
}

/// Titles per row for one collection. iPhone-width and iPad-width windows each
/// remember their own choice; 0 is Automatic, sized by Grid cover size.
struct SeriesGridDensity: DynamicProperty {
    @AppStorage private var compact: Int
    @AppStorage private var regular: Int
    @AppStorage("library.shared.grid.minimum.v1") private var minimum = 140.0
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var textSize
    let collection: SeriesCollection
    private let forcedRegular: Bool?

    init(_ collection: SeriesCollection, regular forcedRegular: Bool? = nil) {
        _ = SeriesLayoutDefaults.prepared
        self.collection = collection
        self.forcedRegular = forcedRegular
        _compact = AppStorage(wrappedValue: 0, collection.columnsKey(regular: false))
        _regular = AppStorage(wrappedValue: 0, collection.columnsKey(regular: true))
    }

    var isRegular: Bool { forcedRegular ?? (sizeClass == .regular) }
    var accessible: Bool { textSize.isAccessibilitySize }
    var preferred: Int { isRegular ? regular : compact }
    func set(_ value: Int) { if isRegular { regular = value } else { compact = value } }
    func columns(width: CGFloat) -> Int {
        // iPhone's anime lists are three across on Automatic, like My Library,
        // which measures the whole screen.
        if collection == .animeBrowse && SeriesLayoutDefaults.phone { return wallColumns(width: width + Spotlight.margin * 2) }
        return SeriesGridLayout.columns(width: Double(width), preferred: preferred, minimum: minimum, accessible: accessible)
    }
    /// Covers in a row of My Library's wall, where Automatic is three on a phone.
    func wallColumns(width: CGFloat) -> Int {
        CoverWallLayout.columns(width: Double(width), preferred: preferred, minimum: minimum, accessible: accessible)
    }
    /// The counts this window can show, or the usual ones before a grid has been measured.
    func choices(width: CGFloat?) -> ClosedRange<Int> {
        guard let width, width > 0 else { return isRegular ? 3...10 : 2...5 }
        return SeriesGridLayout.choices(width: Double(width), accessible: accessible)
    }
    var label: String { preferred == 0 ? "Automatic" : "\(preferred) per row" }

    /// Back to Automatic, for Display options' reset.
    static func resetAll(_ collections: [SeriesCollection] = SeriesCollection.allCases) {
        for collection in collections {
            for regular in [false, true] { UserDefaults.standard.removeObject(forKey: collection.columnsKey(regular: regular)) }
        }
    }
}

/// The last measured width of each collection's grid, so its titles-per-row
/// menu offers what the window can actually show.
@MainActor
final class SeriesGridWidths: ObservableObject {
    static let shared = SeriesGridWidths()
    @Published private(set) var widths: [SeriesCollection: CGFloat] = [:]
    func set(_ width: CGFloat, for collection: SeriesCollection) {
        guard width > 0, abs((widths[collection] ?? 0) - width) > 0.5 else { return }
        widths[collection] = width
    }
}

// MARK: Environment

private struct LibraryCardWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {
    /// The width of each card in a series grid, so cards show the amount of
    /// detail that width allows. Shelves set it to their fixed card width.
    var libraryCardWidth: CGFloat? {
        get { self[LibraryCardWidthKey.self] }
        set { self[LibraryCardWidthKey.self] = newValue }
    }
}

private struct SeriesTitleOverlaidKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Inside a grid card whose title sits on its cover. Set by `seriesCardChrome`,
    /// so badges make room for the title and rows and shelves aren't affected.
    var seriesTitleOverlaid: Bool {
        get { self[SeriesTitleOverlaidKey.self] }
        set { self[SeriesTitleOverlaidKey.self] = newValue }
    }
}

/// The person's choice of where grid cards show their titles.
struct SeriesTitleStyle: DynamicProperty {
    @AppStorage(SeriesTitlePlacement.storageKey) private var saved = SeriesTitlePlacement.classic.rawValue
    var placement: SeriesTitlePlacement { SeriesTitlePlacement(saved: saved) }
    var overlaid: Bool { placement == .overlay }
    var binding: Binding<SeriesTitlePlacement> { Binding(get: { placement }, set: { saved = $0.rawValue }) }
}

enum LibraryCard {
    /// Cards narrower than this show their cover and title only.
    static func isCompact(_ width: CGFloat?) -> Bool { (width ?? .infinity) < 96 }
}

// MARK: Tokens

/// Shared sizes for series cards and the controls above them.
enum SeriesCardStyle {
    static let columnSpacing = CGFloat(SeriesGridLayout.spacing)
    static let rowSpacing: CGFloat = 16
    static let listSpacing: CGFloat = 12
    static func cornerRadius(_ detail: SeriesCardDetail) -> CGFloat { detail == .compact ? 12 : 16 }
    static let rowCornerRadius: CGFloat = 18
    /// The layout controls match the system segmented control's height and corners.
    static let controlHeight: CGFloat = 32
    static let controlRadius: CGFloat = 9
    static let layoutPickerWidth: CGFloat = 108
    static let coverRatio = CGFloat(1 / SeriesCardMetrics.coverAspect)
}

/// The text heights a card reserves, scaled with Dynamic Type, so a card's
/// height never depends on what a series has.
struct SeriesCardLineMetrics: DynamicProperty {
    @ScaledMetric(relativeTo: .subheadline) var titleLine: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) var compactTitleLine: CGFloat = 16
    @ScaledMetric(relativeTo: .caption) var detailLine: CGFloat = 22
    @ScaledMetric(relativeTo: .caption) var chipRow: CGFloat = 44
}

/// The card detail for the current grid, from its card width and text size.
struct SeriesCardDetailReader: DynamicProperty {
    @Environment(\.libraryCardWidth) private var width
    @Environment(\.dynamicTypeSize) private var textSize
    var detail: SeriesCardDetail { SeriesCardDetail.forWidth(width.map { Double($0) }, accessible: textSize.isAccessibilitySize) }
    var accessible: Bool { textSize.isAccessibilitySize }
}

// MARK: Grid

/// A grid with the collection's chosen titles per row. Pinch to change it.
/// Every card gets the same width, so the same detail and the same height.
struct SeriesGrid<Items: RandomAccessCollection, Cell: View>: View where Items.Element: Identifiable {
    private let items: Items
    private let collection: SeriesCollection
    private var density: SeriesGridDensity
    private let identifier: String
    private let cell: (Items.Element) -> Cell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var pinch: CGFloat = 1

    init(_ items: Items, collection: SeriesCollection, identifier: String, @ViewBuilder cell: @escaping (Items.Element) -> Cell) {
        self.items = items
        self.collection = collection
        density = SeriesGridDensity(collection)
        self.identifier = identifier
        self.cell = cell
    }

    var body: some View {
        let count = density.columns(width: width)
        let cardWidth = CGFloat(SeriesGridLayout.cardWidth(width: Double(width), columns: count))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SeriesCardStyle.columnSpacing, alignment: .top), count: count),
                  alignment: .leading, spacing: SeriesCardStyle.rowSpacing) {
            ForEach(items) { item in cell(item) }
        }
        .environment(\.libraryCardWidth, width > 0 ? cardWidth : nil)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { value in
            width = max(0, value)
            SeriesGridWidths.shared.set(width, for: collection)
        }
        .scaleEffect(pinch, anchor: .top)
        .simultaneousGesture(
            MagnifyGesture(minimumScaleDelta: 0.04)
                .onChanged { value in pinch = min(max(value.magnification, 0.92), 1.08) }
                .onEnded { value in
                    let next = SeriesGridLayout.pinched(from: count, magnification: Double(value.magnification),
                                                        width: Double(width), accessible: density.accessible)
                    withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.32)) {
                        pinch = 1
                        if let next { density.set(next) }
                    }
                }
        )
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.32), value: count)
        .sensoryFeedback(.selection, trigger: density.preferred)
        .accessibilityIdentifier(identifier)
    }
}

/// A list of series rows with the shared spacing.
struct SeriesList<Items: RandomAccessCollection, Row: View>: View where Items.Element: Identifiable {
    let items: Items
    let identifier: String
    @ViewBuilder let row: (Items.Element) -> Row
    var body: some View {
        LazyVStack(spacing: SeriesCardStyle.listSpacing) {
            ForEach(items) { item in row(item) }
        }.accessibilityIdentifier(identifier)
    }
}

// MARK: Layout control

/// Grid or list: My Library's segmented control of two icons, the same width
/// and look on every page. VoiceOver reads the segments as Grid and List.
struct SeriesLayoutPicker: View {
    @Binding var selection: SeriesLayoutMode
    let identifier: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Picker("Layout", selection: Binding(get: { selection }, set: { value in
            withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.28)) { selection = value }
        })) {
            Image(systemName: "square.grid.2x2").accessibilityLabel("Grid").tag(SeriesLayoutMode.grid)
            Image(systemName: "list.bullet").accessibilityLabel("List").tag(SeriesLayoutMode.list)
        }
        .pickerStyle(.segmented)
        .frame(width: SeriesCardStyle.layoutPickerWidth)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityIdentifier(identifier)
    }
}

/// Titles per row: the grid icon and the chosen count. Offers what fits this window.
struct SeriesGridSizeMenu: View {
    private var density: SeriesGridDensity
    @ObservedObject private var widths = SeriesGridWidths.shared
    private let identifier: String
    private let showsTitle: Bool
    private var titles = SeriesTitleStyle()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(_ collection: SeriesCollection, identifier: String, showsTitle: Bool = false) {
        density = SeriesGridDensity(collection)
        self.identifier = identifier
        self.showsTitle = showsTitle
    }
    var body: some View {
        let choices = density.choices(width: widths.widths[density.collection])
        Menu {
            Section("Titles per row") {
                MenuChoice(title: "Automatic", selected: density.preferred == 0) { choose(0) }
                    .accessibilityIdentifier("\(optionPrefix)-0")
                ForEach(Array(choices), id: \.self) { count in
                    MenuChoice(title: "\(count) per row", selected: density.preferred == count) { choose(count) }
                        .accessibilityIdentifier("\(optionPrefix)-\(count)")
                }
            }
            Section("Titles, on every grid") {
                ForEach(SeriesTitlePlacement.allCases, id: \.self) { placement in
                    MenuChoice(title: placement.title, selected: titles.placement == placement) {
                        withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.28)) { titles.binding.wrappedValue = placement }
                    }.accessibilityIdentifier("\(optionPrefix)-title-\(placement.rawValue)")
                }
            }
            Section { Text("Pinch the grid to change titles per row") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(showsTitle ? density.label : density.preferred == 0 ? "Auto" : "\(density.preferred)")
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if showsTitle { Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary) }
            }
            // A crowded row must never squeeze "Auto" into "Au"/"to": the label
            // keeps its natural width, and SeriesControlsRow moves the layout
            // control to a line of its own when the row runs out of room.
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(density.preferred > 0 ? Theme.accent : Color.primary)
            .padding(.horizontal, 11)
            .frame(minWidth: 44, minHeight: SeriesCardStyle.controlHeight)
            .background(density.preferred > 0 ? Theme.accent.opacity(0.12) : Theme.surface,
                        in: RoundedRectangle(cornerRadius: SeriesCardStyle.controlRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: SeriesCardStyle.controlRadius, style: .continuous)
                    .stroke(density.preferred > 0 ? Theme.accent.opacity(0.25) : Theme.border).allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Titles per row: \(density.label)")
        .accessibilityIdentifier(identifier)
    }
    /// "library-columns" offers "library-column-option-3", and so on.
    private var optionPrefix: String {
        (identifier.hasSuffix("-columns") ? String(identifier.dropLast("-columns".count)) : identifier) + "-column-option"
    }
    private func choose(_ value: Int) {
        withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.32)) { density.set(value) }
    }
    private var icon: String {
        switch density.preferred {
        case 3: return "square.grid.3x2"
        case 4...: return "square.grid.4x3.fill"
        default: return "square.grid.2x2"
        }
    }
}

/// The standard layout control: the titles-per-row button, shown only for the
/// grid, then grid or list. My Library's controls, used everywhere.
struct SeriesLayoutControl: View {
    private var layout: SeriesLayoutChoice
    private let collection: SeriesCollection
    private let identifier: String
    private let columnsIdentifier: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(_ collection: SeriesCollection, identifier: String, columnsIdentifier: String) {
        layout = SeriesLayoutChoice(collection)
        self.collection = collection
        self.identifier = identifier
        self.columnsIdentifier = columnsIdentifier
    }
    var body: some View {
        HStack(spacing: 8) {
            if layout.isGrid {
                SeriesGridSizeMenu(collection, identifier: columnsIdentifier)
                    .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
            }
            SeriesLayoutPicker(selection: layout.binding, identifier: identifier)
        }
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.28), value: layout.mode)
    }
}

/// A page's control row: its own controls on the left, the layout control on
/// the right. When that row would be too tight, the layout control takes a line of its own.
struct SeriesControlsRow<Leading: View, Trailing: View>: View {
    private let collection: SeriesCollection
    private let identifier: String
    private let columnsIdentifier: String
    private let leading: Leading
    private let trailing: Trailing
    init(_ collection: SeriesCollection, identifier: String, columnsIdentifier: String,
         @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.collection = collection
        self.identifier = identifier
        self.columnsIdentifier = columnsIdentifier
        self.leading = leading()
        self.trailing = trailing()
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                leading
                Spacer(minLength: 8)
                SeriesLayoutControl(collection, identifier: identifier, columnsIdentifier: columnsIdentifier)
                trailing
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    leading
                    Spacer(minLength: 8)
                    trailing
                }
                SeriesLayoutControl(collection, identifier: identifier, columnsIdentifier: columnsIdentifier)
            }
        }
    }
}

extension SeriesControlsRow where Trailing == EmptyView {
    init(_ collection: SeriesCollection, identifier: String, columnsIdentifier: String, @ViewBuilder leading: () -> Leading) {
        self.init(collection, identifier: identifier, columnsIdentifier: columnsIdentifier, leading: leading, trailing: { EmptyView() })
    }
}

/// Titles per row for every collection, in Display options.
struct LibraryGridSettings: View {
    let regular: Bool
    var collections = SeriesCollection.allCases
    var body: some View {
        ForEach(collections, id: \.self) { collection in
            LibraryGridSettingRow(density: SeriesGridDensity(collection, regular: regular))
        }
    }
}

private struct LibraryGridSettingRow: View {
    var density: SeriesGridDensity
    var body: some View {
        Picker(density.collection.title, selection: Binding(get: { density.preferred }, set: { density.set($0) })) {
            Text("Automatic").tag(0)
            ForEach(Array(density.choices(width: nil)), id: \.self) { Text("\($0) per row").tag($0) }
        }.accessibilityIdentifier("library-display-columns-\(density.collection.rawValue)")
    }
}

// MARK: Card shell

/// A series cover at the shared portrait shape. The content fills it.
struct SeriesCardCover<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.seriesTitleOverlaid) private var overlaid
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
    var body: some View {
        Color.clear
            .aspectRatio(SeriesCardStyle.coverRatio, contentMode: .fit)
            .overlay { content() }
            .overlay { if overlaid { SeriesTitleScrim() } }
            .clipped()
            .contentShape(Rectangle())
    }
}

/// Darkens the lower part of a cover so a white title on it stays readable,
/// whatever the artwork. It sits under the progress bar and badges.
struct SeriesTitleScrim: View {
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: textSize.isAccessibilitySize ? 0.15 : 0.35),
                               .init(color: .black.opacity(0.62), location: textSize.isAccessibilitySize ? 0.5 : 0.68),
                               .init(color: .black.opacity(0.88), location: 1)], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The title and detail lines under a grid cover, or on its lower part when
/// titles are overlaid. Under the cover, their height depends only on
/// the card's width and the text size, so every card in a grid lines up.
/// Each detail line is one line; longer text truncates.
struct SeriesCardInfo<Details: View>: View {
    let title: String
    var titleIdentifier: String? = nil
    /// Off keeps every card in the grid to its cover and title.
    var showsDetails = true
    @ViewBuilder let details: (SeriesCardDetail) -> Details
    @Environment(\.seriesTitleOverlaid) private var overlaid
    private var reader = SeriesCardDetailReader()
    private var lines = SeriesCardLineMetrics()
    init(title: String, titleIdentifier: String? = nil, showsDetails: Bool = true,
         @ViewBuilder details: @escaping (SeriesCardDetail) -> Details) {
        self.title = title
        self.titleIdentifier = titleIdentifier
        self.showsDetails = showsDetails
        self.details = details
    }
    var body: some View {
        if overlaid { onCover } else { underCover }
    }
    /// Takes no height of its own: it follows the cover in the card, so its text
    /// rises from the cover's bottom edge. One line of details where they fit.
    private var onCover: some View {
        let detail = showsDetails ? min(reader.detail, .standard) : .compact
        let compact = reader.detail == .compact
        return Color.clear.frame(height: 0).frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(compact ? .caption2.weight(.bold) : .subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(SeriesCardMetrics.titleLines(accessible: reader.accessible))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier(ifPresent: titleIdentifier)
                    if detail.detailLines > 0 {
                        VStack(alignment: .leading, spacing: 0) { details(detail) }
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: lines.detailLine, alignment: .leading)
                            .clipped()
                    }
                }
                .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                .padding(.horizontal, compact ? 6 : 9).padding(.bottom, compact ? 6 : 9)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.colorScheme, .dark)
                .allowsHitTesting(false)
            }
    }
    private var underCover: some View {
        let detail = showsDetails ? reader.detail : .compact
        let compact = detail == .compact
        let titleLines = SeriesCardMetrics.titleLines(accessible: reader.accessible)
        let titleHeight = CGFloat(titleLines) * (compact ? lines.compactTitleLine : lines.titleLine)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                .lineLimit(titleLines)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: titleHeight, maxHeight: titleHeight, alignment: .topLeading)
                .accessibilityIdentifier(ifPresent: titleIdentifier)
            if detail.detailLines > 0 {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    VStack(alignment: .leading, spacing: 4) { details(detail) }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(height: CGFloat(detail.detailLines) * (lines.detailLine + 4) - 4)
                .clipped()
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, compact ? 7 : 10)
        .padding(.vertical, compact ? 7 : 10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The row of genres or tags at the bottom of a full-size card. The space is
/// kept even when a series has none. Hidden on smaller cards, and when the
/// title is on the cover, which leaves nothing under it.
struct SeriesCardChips<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.seriesTitleOverlaid) private var overlaid
    private var reader = SeriesCardDetailReader()
    private var lines = SeriesCardLineMetrics()
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
    var body: some View {
        if reader.detail.showsChips && !overlaid {
            ZStack(alignment: .leading) {
                Color.clear
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: lines.chipRow)
            .clipped()
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
    }
}

/// A thin reading or watching progress bar along the bottom of a cover.
struct SeriesCoverProgress: View {
    let value: Double?
    var tint: Color = Theme.accent
    var body: some View {
        if let value, value > 0 {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.45))
                    Rectangle().fill(tint).frame(width: geometry.size.width * min(1, max(0, value)))
                }
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A score on a cover's corner, the same for anime, manga and novels.
/// `score` is out of 100, shown out of 10 like AniList's.
struct SeriesScoreBadge: View {
    let score: Double
    var identifier: String? = nil
    @Environment(\.seriesTitleOverlaid) private var overlaid
    init(score: Double, identifier: String? = nil) { self.score = score; self.identifier = identifier }
    var body: some View {
        GeometryReader { geometry in
            let metrics = CoverBadgeMetrics(width: geometry.size.width, style: .tile)
            Color.clear.overlay(alignment: overlaid ? .topTrailing : .bottomTrailing) {
                HStack(spacing: metrics.spacing) {
                    Image(systemName: "star.fill").foregroundStyle(Color.yellow)
                    Text(score / 10, format: .number.precision(.fractionLength(1))).foregroundStyle(Color.white)
                }
                .font(.system(size: metrics.ratingSize, weight: .semibold)).monospacedDigit()
                .padding(.horizontal, metrics.horizontalPadding).padding(.vertical, metrics.verticalPadding)
                .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: metrics.radius))
                .fixedSize()
                .padding(metrics.inset)
                // On narrow covers it goes below the format badge rather than into it.
                .padding(.top, overlaid && geometry.size.width < 115 ? metrics.dubSize + metrics.verticalPadding * 2 + metrics.inset + 3 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Rated \(score / 10, specifier: "%.1f") out of 10"))
                .accessibilityIdentifier(identifier ?? "series-score")
            }
        }
        .allowsHitTesting(false)
    }
}

/// A series' format (Manga, Novel, Manhwa…) on a cover's top corner, sized to the cover.
struct SeriesFormatBadge: View {
    let title: String
    var body: some View {
        GeometryReader { geometry in
            let metrics = CoverBadgeMetrics(width: geometry.size.width, style: .tile)
            Text(title.uppercased())
                .font(.system(size: metrics.dubSize, weight: .heavy)).tracking(metrics.letterSpacing)
                .foregroundStyle(Color.white).lineLimit(1)
                .padding(.horizontal, metrics.horizontalPadding).padding(.vertical, metrics.verticalPadding)
                .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: metrics.radius))
                .fixedSize()
                .padding(metrics.inset)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A row of small tags that runs off the card's edge rather than wrapping.
/// It fills the space it's given, so give it a height.
struct SeriesTagRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        Color.clear
            .overlay(alignment: .leading) { HStack(spacing: 6) { content() }.fixedSize() }
            .clipped()
    }
}

/// A genre or tag name, the same shape as the anime genre buttons.
struct SeriesTagChip: View {
    let title: String
    var body: some View {
        Text(title).font(.caption.weight(.medium)).lineLimit(1).fixedSize()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.secondarySurface, in: Capsule())
            .overlay { Capsule().stroke(Theme.border, lineWidth: 1) }
    }
}

extension View {
    /// The shared card surface: background, border and corners.
    func seriesCardChrome(highlighted: Bool = false) -> some View { modifier(SeriesCardChrome(highlighted: highlighted)) }
    /// The same surface with the title in a given place, for the samples in Settings.
    func seriesCardChrome(placement: SeriesTitlePlacement) -> some View { modifier(SeriesCardChrome(highlighted: false, placement: placement)) }
}

private struct SeriesCardChrome: ViewModifier {
    let highlighted: Bool
    private var reader = SeriesCardDetailReader()
    private var titles = SeriesTitleStyle()
    private let placement: SeriesTitlePlacement?
    init(highlighted: Bool, placement: SeriesTitlePlacement? = nil) { self.highlighted = highlighted; self.placement = placement }
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SeriesCardStyle.cornerRadius(reader.detail), style: .continuous)
        content
            .environment(\.seriesTitleOverlaid, placement.map { $0 == .overlay } ?? titles.overlaid)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Theme.surface, in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(highlighted ? Theme.accent : Theme.border, lineWidth: highlighted ? 3 : 1).allowsHitTesting(false) }
            .contentShape(shape)
    }
}

// MARK: List row shell

/// A list row: cover on the left, title and details beside it, and an optional
/// row of genres along the bottom. Every row with the same cover width is the
/// same height; long titles and extra details truncate instead of growing it.
struct SeriesListRow<Main: View, Footer: View>: View {
    let posterWidth: CGFloat
    var reservesFooter = true
    @ViewBuilder let main: () -> Main
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var textSize
    private var lines = SeriesCardLineMetrics()
    init(posterWidth: CGFloat, reservesFooter: Bool = true, @ViewBuilder main: @escaping () -> Main,
         @ViewBuilder footer: @escaping () -> Footer) {
        self.posterWidth = posterWidth
        self.reservesFooter = reservesFooter
        self.main = main
        self.footer = footer
    }
    var body: some View {
        let height = CGFloat(SeriesCardMetrics.rowHeight(posterWidth: Double(posterWidth), titleLine: Double(lines.titleLine),
            detailLine: Double(lines.detailLine), chipRow: reservesFooter ? Double(lines.chipRow) : 0,
            accessible: textSize.isAccessibilitySize))
        let shape = RoundedRectangle(cornerRadius: SeriesCardStyle.rowCornerRadius, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            main().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if reservesFooter {
                footer()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: lines.chipRow)
                    .clipped()
                    .padding(.leading, posterWidth + 12).padding(.trailing, 12).padding(.bottom, 8)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: shape)
        .clipShape(shape)
        .overlay { shape.stroke(Theme.border, lineWidth: 1).allowsHitTesting(false) }
    }
}

extension SeriesListRow where Footer == EmptyView {
    /// A row without a footer row of tags.
    init(posterWidth: CGFloat, @ViewBuilder main: @escaping () -> Main) {
        self.init(posterWidth: posterWidth, reservesFooter: false, main: main, footer: { EmptyView() })
    }
}

/// The inside of a list row: the cover filling the row's height, then the
/// title and up to three detail lines.
struct SeriesRowContent<Cover: View, Details: View>: View {
    let title: String
    let posterWidth: CGFloat
    var reservesFooter = true
    var titleIdentifier: String? = nil
    @ViewBuilder let cover: () -> Cover
    @ViewBuilder let details: () -> Details
    private var lines = SeriesCardLineMetrics()
    @Environment(\.dynamicTypeSize) private var textSize
    init(title: String, posterWidth: CGFloat, reservesFooter: Bool = true, titleIdentifier: String? = nil,
         @ViewBuilder cover: @escaping () -> Cover, @ViewBuilder details: @escaping () -> Details) {
        self.title = title
        self.posterWidth = posterWidth
        self.reservesFooter = reservesFooter
        self.titleIdentifier = titleIdentifier
        self.cover = cover
        self.details = details
    }
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: posterWidth)
                .overlay { cover() }
                .clipped()
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                    .lineLimit(SeriesCardMetrics.titleLines(accessible: textSize.isAccessibilitySize))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier(ifPresent: titleIdentifier)
                VStack(alignment: .leading, spacing: 4) { details() }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(12)
            .padding(.bottom, reservesFooter ? lines.chipRow : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
        .contentShape(Rectangle())
    }
}

/// The width of list-row covers on a page, from Display options.
struct SeriesListPosterWidth: DynamicProperty {
    private var posters = PosterPreferences(.library)
    @Environment(\.dynamicTypeSize) private var textSize
    func width(in available: CGFloat) -> CGFloat {
        CGFloat(LibraryArtworkSizing.listWidth(preferred: posters.listWidth, availableWidth: Double(max(0, available)),
                                               accessible: textSize.isAccessibilitySize))
    }
}
