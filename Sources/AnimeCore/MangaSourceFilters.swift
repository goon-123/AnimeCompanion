import Foundation

/// One of a source's own search filters, as Mihon's filter sheet shows
/// them: the runtime describes the extension's `getFilterList()`, and the
/// same shape goes back with a search to carry the reader's choices.
public struct MangaSourceFilter: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case header, separator, select, text, checkbox, tristate, group, sort, unsupported
    }
    public struct SortState: Codable, Hashable, Sendable {
        public var index: Int
        public var ascending: Bool
        public init(index: Int, ascending: Bool) { self.index = index; self.ascending = ascending }
    }
    /// A three-state filter: ignored, included or excluded (Mihon's 0, 1, 2).
    public static let ignored = 0, included = 1, excluded = 2

    public var kind: Kind
    public var name: String
    /// Choices of a select or sort filter.
    public var options: [String]
    /// Children of a group.
    public var filters: [MangaSourceFilter]
    /// The chosen option of a select, or a three-state filter's state.
    public var index: Int
    public var checked: Bool
    public var text: String
    /// The chosen sort, if any; a source may start with none.
    public var sort: SortState?

    public init(kind: Kind, name: String, options: [String] = [], filters: [MangaSourceFilter] = [],
                index: Int = 0, checked: Bool = false, text: String = "", sort: SortState? = nil) {
        self.kind = kind; self.name = name; self.options = options; self.filters = filters
        self.index = index; self.checked = checked; self.text = text; self.sort = sort
    }

    private enum CodingKeys: String, CodingKey { case type, name, options, filters, state, value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? container.decode(Kind.self, forKey: .type)) ?? .unsupported
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
        options = (try? container.decodeIfPresent([String].self, forKey: .options)) ?? []
        filters = try kind == .group ? (container.decodeIfPresent([MangaSourceFilter].self, forKey: .filters) ?? []) : []
        index = 0; checked = false; text = ""; sort = nil
        switch kind {
        case .select, .tristate: index = (try? container.decode(Int.self, forKey: .state)) ?? 0
        case .checkbox: checked = (try? container.decode(Bool.self, forKey: .state)) ?? false
        case .text: text = (try? container.decode(String.self, forKey: .state)) ?? ""
        case .sort: sort = try? container.decodeIfPresent(SortState.self, forKey: .state)
        default: break
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .type)
        try container.encode(name, forKey: .name)
        if !options.isEmpty { try container.encode(options, forKey: .options) }
        switch kind {
        case .group: try container.encode(filters, forKey: .filters)
        case .select:
            try container.encode(index, forKey: .state)
            // The label lets the runtime follow an option that moved.
            if options.indices.contains(index) { try container.encode(options[index], forKey: .value) }
        case .tristate: try container.encode(index, forKey: .state)
        case .checkbox: try container.encode(checked, forKey: .state)
        case .text: try container.encode(text, forKey: .state)
        case .sort: try container.encode(sort, forKey: .state)
        default: break
        }
    }

    /// Mihon's sort behavior: picking the current option flips its
    /// direction; picking another starts it descending.
    public mutating func chooseSort(_ option: Int) {
        guard options.indices.contains(option) else { return }
        if let sort, sort.index == option { self.sort = SortState(index: option, ascending: !sort.ascending) }
        else { sort = SortState(index: option, ascending: false) }
    }

    /// Ignored → included → excluded → ignored.
    public mutating func cycleTriState() { index = (index + 1) % 3 }

    /// Filters whose choice differs from the source's defaults, counting
    /// each changed filter inside a group.
    public static func changes(_ current: [MangaSourceFilter], from defaults: [MangaSourceFilter]) -> Int {
        zip(current, defaults).reduce(into: 0) { count, pair in
            let (now, initial) = pair
            guard now.kind == initial.kind, now.name == initial.name else { count += 1; return }
            switch now.kind {
            case .group: count += changes(now.filters, from: initial.filters)
            case .select, .tristate: count += now.index == initial.index ? 0 : 1
            case .checkbox: count += now.checked == initial.checked ? 0 : 1
            case .text: count += now.text == initial.text ? 0 : 1
            case .sort: count += now.sort == initial.sort ? 0 : 1
            default: break
            }
        } + abs(current.count - defaults.count)
    }

    /// A stable text form of the choices, for telling searches apart.
    public static func fingerprint(_ filters: [MangaSourceFilter]) -> String {
        guard !filters.isEmpty else { return "" }
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(filters)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// The runtime's answer to a `filters` command.
public struct MangaSourceFilterSheet: Codable, Sendable {
    public var filters: [MangaSourceFilter]
    public init(filters: [MangaSourceFilter]) { self.filters = filters }
}
