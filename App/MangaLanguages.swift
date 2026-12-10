import SwiftUI
import AnimeCore

/// Source languages grouped by language: "es", "es-419", "es-ES" and "es_MX"
/// are one Spanish entry, so filters never list a language twice.
enum MangaLanguages {
    static func base(_ code: String) -> String { MangaExtensionDescriptor.baseLanguage(code) }
    static func name(_ code: String) -> String {
        let base = base(code)
        switch base {
        case "all": return "Multilingual"
        case "other": return "Other"
        default: return Locale.current.localizedString(forLanguageCode: base)?.capitalized(with: .current) ?? base.uppercased()
        }
    }
    /// "" means all languages; multilingual sources match every language.
    static func matches(_ code: String, filter: String) -> Bool {
        filter.isEmpty || code == "all" || base(code) == base(filter)
    }
    /// One entry per language: the device's languages first, then by name.
    static func options(_ codes: [String]) -> [String] {
        let preferred = Locale.preferredLanguages.map(base)
        return Set(codes.map(base)).subtracting(["all"]).sorted { a, b in
            let first = preferred.firstIndex(of: a) ?? Int.max, second = preferred.firstIndex(of: b) ?? Int.max
            if first != second { return first < second }
            return name(a).localizedStandardCompare(name(b)) == .orderedAscending
        }
    }
    /// "Spanish, English +2" for a list of source languages.
    static func summary(_ codes: [String], limit: Int = 2) -> String {
        if codes.allSatisfy({ $0 == "all" }) { return "Multilingual" }
        let names = options(codes).map(name)
        return names.prefix(limit).joined(separator: ", ") + (names.count > limit ? " +\(names.count - limit)" : "")
    }
}

/// "All languages" plus one chip per language, scrolling sideways.
struct MangaLanguageChips: View {
    @Binding var selection: String
    let codes: [String]
    var body: some View {
        let options = MangaLanguages.options(codes)
        if options.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("All languages", selected: selection.isEmpty) { selection = "" }
                    ForEach(options, id: \.self) { code in
                        let selected = !selection.isEmpty && MangaLanguages.base(selection) == code
                        chip(MangaLanguages.name(code), selected: selected) { selection = selected ? "" : code }
                    }
                }.padding(.horizontal, 1)
            }.accessibilityIdentifier("manga-source-language")
        }
    }
    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(selected ? Color.black : .primary)
                .background(selected ? AnyShapeStyle(MangaStyle.accent) : AnyShapeStyle(MangaStyle.surface), in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
