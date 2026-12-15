import SwiftUI
import UIKit
import AnimeCore

/// The My Library grid a titles-per-row choice belongs to.
enum LibraryGridScope: String, CaseIterable {
    case all, anime, reading
    var title: String {
        switch self { case .all: return "All"; case .anime: return "Anime"; case .reading: return "Manga & Novels" }
    }
}

/// Titles per row for one library tab. iPhone-width and iPad-width windows each
/// remember their own choice; 0 is Automatic, sized by Grid cover size.
struct LibraryGridDensity: DynamicProperty {
    @AppStorage private var compact: Int
    @AppStorage private var regular: Int
    @AppStorage("library.shared.grid.minimum.v1") private var minimum = 140.0
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var textSize
    let scope: LibraryGridScope

    init(_ scope: LibraryGridScope, regular forcedRegular: Bool? = nil) {
        self.scope = scope
        Self.migrateOldAnimeColumns()
        _compact = AppStorage(wrappedValue: 0, Self.key(scope, regular: false))
        _regular = AppStorage(wrappedValue: 0, Self.key(scope, regular: true))
        self.forcedRegular = forcedRegular
    }
    private let forcedRegular: Bool?

    static func key(_ scope: LibraryGridScope, regular: Bool) -> String {
        "library.grid.\(scope.rawValue).columns.\(regular ? "regular" : "compact")"
    }

    var isRegular: Bool { forcedRegular ?? (sizeClass == .regular) }
    var preferred: Int { isRegular ? regular : compact }
    var range: ClosedRange<Int> { LibraryGridLayout.range(regular: isRegular) }
    func set(_ value: Int) { if isRegular { regular = value } else { compact = value } }
    func columns(width: CGFloat) -> Int {
        LibraryGridLayout.columns(width: Double(width), preferred: preferred, regular: isRegular,
                                  minimum: minimum, accessible: textSize.isAccessibilitySize)
    }
    var label: String { preferred == 0 ? "Automatic" : "\(preferred) per row" }

    /// Back to Automatic on every tab, for Display options' reset.
    static func resetAll() {
        for scope in LibraryGridScope.allCases {
            for regular in [false, true] { UserDefaults.standard.removeObject(forKey: key(scope, regular: regular)) }
        }
    }

    /// The Anime tab's old “per row” menu saved a count its grid never used.
    /// Carry a choice someone made there over to the grid that now honours it.
    private static func migrateOldAnimeColumns() {
        let defaults = UserDefaults.standard, flag = "library.grid.migrated.v1"
        guard !defaults.bool(forKey: flag) else { return }
        defaults.set(true, forKey: flag)
        guard let old = defaults.object(forKey: "library.columns") as? Int, old > 0 else { return }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let range = LibraryGridLayout.range(regular: pad)
        defaults.set(min(max(old, range.lowerBound), range.upperBound), forKey: key(.anime, regular: pad))
    }
}

private struct LibraryCardWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {
    /// The width of each card in a library grid, so tiles can drop detail when narrow.
    var libraryCardWidth: CGFloat? {
        get { self[LibraryCardWidthKey.self] }
        set { self[LibraryCardWidthKey.self] = newValue }
    }
}

enum LibraryCard {
    /// Cards narrower than this show their cover and title only.
    static func isCompact(_ width: CGFloat?) -> Bool { (width ?? .infinity) < 100 }
}

/// A My Library grid with the tab's chosen titles per row. Pinch to change it.
struct LibraryPosterGrid<Items: RandomAccessCollection, Cell: View>: View where Items.Element: Identifiable {
    private let items: Items
    private var density: LibraryGridDensity
    private let identifier: String
    private let cell: (Items.Element) -> Cell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var pinch: CGFloat = 1

    init(_ items: Items, scope: LibraryGridScope, identifier: String, @ViewBuilder cell: @escaping (Items.Element) -> Cell) {
        self.items = items
        density = LibraryGridDensity(scope)
        self.identifier = identifier
        self.cell = cell
    }

    var body: some View {
        let count = density.columns(width: width)
        let cardWidth = CGFloat(LibraryGridLayout.cardWidth(width: Double(width), columns: count))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: CGFloat(LibraryGridLayout.spacing), alignment: .top), count: count),
                  alignment: .leading, spacing: cardWidth < 100 ? 16 : 22) {
            ForEach(items) { item in cell(item) }
        }
        .environment(\.libraryCardWidth, width > 0 ? cardWidth : nil)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(0, $0) }
        .scaleEffect(pinch, anchor: .top)
        .simultaneousGesture(
            MagnifyGesture(minimumScaleDelta: 0.04)
                .onChanged { value in pinch = min(max(value.magnification, 0.92), 1.08) }
                .onEnded { value in
                    let next = LibraryGridLayout.pinched(from: count, magnification: Double(value.magnification), regular: density.isRegular)
                    withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.32)) {
                        pinch = 1
                        if let next { density.set(next) }
                    }
                }
        )
        .animation(.snappy(duration: reduceMotion ? 0.12 : 0.32), value: density.preferred)
        .sensoryFeedback(.selection, trigger: density.preferred)
        .accessibilityIdentifier(identifier)
    }
}

/// Titles per row for one tab, from the library's controls.
struct LibraryGridMenu: View {
    private var density: LibraryGridDensity
    private let identifier: String
    private let height: CGFloat
    private let showsTitle: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// `height` matches the controls beside it: 34 next to a segmented picker, 44 next to icon buttons.
    /// `showsTitle` spells the choice out when the menu sits on a line of its own.
    init(_ scope: LibraryGridScope, identifier: String, height: CGFloat = 34, showsTitle: Bool = false) {
        density = LibraryGridDensity(scope)
        self.identifier = identifier
        self.height = height
        self.showsTitle = showsTitle
    }
    var body: some View {
        Menu {
            Section("Titles per row") {
                MenuChoice(title: "Automatic", selected: density.preferred == 0) { choose(0) }
                    .accessibilityIdentifier("\(optionPrefix)-0")
                ForEach(Array(density.range), id: \.self) { count in
                    MenuChoice(title: "\(count) per row", selected: density.preferred == count) { choose(count) }
                        .accessibilityIdentifier("\(optionPrefix)-\(count)")
                }
            }
            Section { Text("Pinch the grid to change this") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                if showsTitle {
                    Text(density.preferred == 0 ? "Automatic per row" : "\(density.preferred) per row").monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                } else if density.preferred > 0 {
                    Text("\(density.preferred)").monospacedDigit()
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(density.preferred > 0 ? Theme.accent : .primary)
            .padding(.horizontal, 10).frame(minWidth: 44, minHeight: height)
            .background(density.preferred > 0 ? Theme.accent.opacity(0.12) : Theme.surface, in: RoundedRectangle(cornerRadius: height > 40 ? 12 : 10))
            .overlay { RoundedRectangle(cornerRadius: height > 40 ? 12 : 10).stroke(density.preferred > 0 ? Theme.accent.opacity(0.25) : Theme.border).allowsHitTesting(false) }
            .contentTransition(.numericText())
            .frame(minHeight: 44).contentShape(Rectangle())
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

/// A tab's control row with the titles-per-row menu just before its trailing
/// controls. When that row would be too tight, the menu takes a line of its own.
struct LibraryGridControls<Leading: View, Trailing: View>: View {
    private let scope: LibraryGridScope
    private let identifier: String
    private let height: CGFloat
    private let showsMenu: Bool
    private let leading: Leading
    private let trailing: Trailing
    init(_ scope: LibraryGridScope, identifier: String, height: CGFloat = 34, showsMenu: Bool,
         @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.scope = scope
        self.identifier = identifier
        self.height = height
        self.showsMenu = showsMenu
        self.leading = leading()
        self.trailing = trailing()
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                leading
                Spacer(minLength: 8)
                if showsMenu { LibraryGridMenu(scope, identifier: identifier, height: height).transition(.opacity) }
                trailing
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    leading
                    Spacer(minLength: 8)
                    trailing
                }
                if showsMenu { LibraryGridMenu(scope, identifier: identifier, height: 34, showsTitle: true).transition(.opacity) }
            }
        }
    }
}

/// Titles per row for every tab, in Display options.
struct LibraryGridSettings: View {
    let regular: Bool
    var body: some View {
        ForEach(LibraryGridScope.allCases, id: \.self) { scope in
            LibraryGridSettingRow(density: LibraryGridDensity(scope, regular: regular))
        }
    }
}

private struct LibraryGridSettingRow: View {
    var density: LibraryGridDensity
    var body: some View {
        Picker(density.scope.title, selection: Binding(get: { density.preferred }, set: { density.set($0) })) {
            Text("Automatic").tag(0)
            ForEach(Array(density.range), id: \.self) { Text("\($0) per row").tag($0) }
        }.accessibilityIdentifier("library-display-columns-\(density.scope.rawValue)")
    }
}
