import SwiftUI
import NaturalLanguage
import Translation
import AnimeCore

// Searching by title, one way everywhere: finding a source for a MangaBaka
// series, finding other sources for a source's title, and linking a source to
// MangaBaka all use these titles and this field.

extension MangaReadingStore {
    /// What to search for when looking for `title` elsewhere: its cleaned title,
    /// known names, names in its description and its linked sources' titles.
    func titleOptions(for title: MangaTitleReference, series: MangaBakaSeries? = nil) -> [SeriesTitleOption] {
        let known = catalog.identities[title.id]?.titles ?? []
        let linked = linkedSources(of: title.id).filter { $0.id != title.id }.map { SeriesTitleCleaner.clean($0.title.manga.title) }
        return SeriesTitleOptions.make(title: title.manga.title, description: title.manga.description, known: known + linked,
                                       series: series, translated: TitleTranslations.shared.known(title.manga.title))
    }
}

/// Automatic translations of titles, kept so a title is translated once.
@MainActor
final class TitleTranslations {
    static let shared = TitleTranslations()
    private static let key = "series.titleTranslations.v1"
    private var values: [String: String] = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]

    func known(_ title: String) -> [String] { values[SeriesTitleOption.key(title)].map { [$0] } ?? [] }
    func remember(_ translation: String, for title: String) {
        if values.count >= 500 { values.removeAll() }
        values[SeriesTitleOption.key(title)] = translation
        UserDefaults.standard.set(values, forKey: Self.key)
    }
    /// The language to translate a title from, or nil when it already reads as English or can't be told.
    static func language(of title: String) -> Locale.Language? {
        switch SeriesTitleScript(title) {
        case .japanese: return Locale.Language(identifier: "ja")
        case .korean: return Locale.Language(identifier: "ko")
        case .chinese: return Locale.Language(identifier: "zh-Hans")
        case .other: return nil
        case .latin:
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(title)
            // Short titles are easy to misread, so only a clear answer counts.
            guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence >= 0.75,
                  [.spanish, .portuguese, .french, .german, .italian, .indonesian, .vietnamese].contains(language) else { return nil }
            return Locale.Language(identifier: language.rawValue)
        }
    }
}

/// An editable title with every known name of the series as a chip under it.
/// The chip being searched is filled. “All titles” searches the first few together.
struct SeriesTitleSearchField: View {
    @Binding var query: String
    @Binding var searchesAll: Bool
    let options: [SeriesTitleOption]
    var prompt = "Series title"
    var identifier = "manga-search"
    /// The title automatic translation starts from.
    var original: String? = nil
    @State private var typed: [String] = []
    @State private var translated: [String] = []
    @State private var translating = false
    @State private var translationFailed = false
    @FocusState private var editing: Bool

    private var search: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The known titles, then translations made here and searches typed here.
    private var chips: [SeriesTitleOption] {
        var seen = Set<String>()
        return (options + translated.map { SeriesTitleOption($0, .translated) } + typed.map { SeriesTitleOption($0, .manual) })
            .filter { seen.insert($0.id).inserted }
    }
    private var selected: String? { searchesAll || search.isEmpty ? nil : SeriesTitleOption.key(search) }
    /// Translation is a fallback: offered while no known name is in English.
    private var translatable: Locale.Language? {
        guard #available(iOS 18.0, *), let original, !options.contains(where: { $0.kind == .english || $0.kind == .translated }), translated.isEmpty else { return nil }
        return TitleTranslations.language(of: SeriesTitleCleaner.clean(original))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(prompt, text: $query).submitLabel(.search).autocorrectionDisabled()
                    .focused($editing)
                    .onSubmit { editing = false; keepTyped() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier(identifier + "-title")
                Button { query = ""; searchesAll = false; editing = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44)
                }.buttonStyle(.plain).opacity(query.isEmpty ? 0 : 1).disabled(query.isEmpty)
                    .accessibilityHidden(query.isEmpty).accessibilityLabel("Clear series title")
                    .accessibilityIdentifier(identifier + "-clear")
            }.padding(.leading, 12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            if chips.count > 1 || translatable != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if SeriesTitleOptions.searchAll(chips).count > 1 { allChip }
                        ForEach(chips) { chip($0) }
                        if let translatable { translateChip(from: translatable) }
                    }.padding(.vertical, 1)
                }
                .scrollClipDisabled()
                .accessibilityElement(children: .contain).accessibilityLabel("Titles to search with")
                .accessibilityIdentifier(identifier + "-options")
            }
            if translationFailed {
                Text("This title couldn't be translated on this device.").font(.caption).foregroundStyle(.secondary)
            }
        }
        // Typing narrows the search back to one title.
        .onChange(of: query) { _, _ in if editing && searchesAll { searchesAll = false } }
        .modifier(TitleTranslator(text: SeriesTitleCleaner.clean(original ?? ""), language: translatable, running: $translating) { result in
            guard let result, let original else { translationFailed = true; return }
            TitleTranslations.shared.remember(result, for: original)
            translated = [result]
            searchesAll = false; query = result
        })
    }

    private var allChip: some View {
        let count = SeriesTitleOptions.searchAll(chips).count
        return Button { searchesAll = true; editing = false } label: {
            label("All titles", note: "Search \(count) together", symbol: "square.stack.3d.down.right", selected: searchesAll)
        }.buttonStyle(.plain).accessibilityAddTraits(searchesAll ? .isSelected : [])
            .accessibilityLabel("Search all titles").accessibilityValue("\(count) titles")
            .accessibilityIdentifier(identifier + "-all")
    }
    private func chip(_ option: SeriesTitleOption) -> some View {
        let on = selected == option.id
        return Button {
            keepTyped()
            searchesAll = false; query = option.text; editing = false
        } label: { label(option.text, note: option.kind.label, symbol: option.kind == .translated ? "translate" : nil, selected: on) }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityLabel(option.text).accessibilityValue(option.kind.label)
            .accessibilityIdentifier(identifier + "-option-" + option.kind.rawValue)
    }
    private func translateChip(from language: Locale.Language) -> some View {
        Button { translationFailed = false; translating = true } label: {
            label(translating ? "Translating…" : "Translate title", note: "On this device", symbol: "translate", selected: false)
        }.buttonStyle(.plain).disabled(translating).accessibilityIdentifier(identifier + "-translate")
    }
    private func label(_ text: String, note: String, symbol: String?, selected: Bool) -> some View {
        HStack(spacing: 7) {
            if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
            else if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)) }
            VStack(alignment: .leading, spacing: 1) {
                Text(text).font(.subheadline.weight(selected ? .semibold : .medium)).lineLimit(1)
                    .foregroundStyle(selected ? Theme.accent : Color.primary)
                Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .foregroundStyle(selected ? Theme.accent : Color.secondary)
        .padding(.horizontal, 13).padding(.vertical, 6).frame(minHeight: 48).frame(maxWidth: 260)
        .background(selected ? Theme.accent.opacity(0.14) : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(selected ? Theme.accent.opacity(0.55) : Theme.border) }
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }
    /// A search typed by hand stays as a chip after another title is tried.
    private func keepTyped() {
        let text = search
        guard !text.isEmpty, !chips.contains(where: { $0.id == SeriesTitleOption.key(text) }) else { return }
        typed = Array((typed + [text]).suffix(4))
    }
}

extension SeriesTitleSearchField {
    /// The titles a search should ask for: every one, or just the field's.
    static func queries(_ query: String, all: Bool, options: [SeriesTitleOption]) -> [String] {
        let text = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard all else { return text.isEmpty ? [] : [text] }
        return SeriesTitleOptions.searchAll(options)
    }
}

/// Runs Apple's on-device translation once each time `running` turns on.
private struct TitleTranslator: ViewModifier {
    let text: String
    let language: Locale.Language?
    @Binding var running: Bool
    let done: (String?) -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(OnDeviceTranslator(text: text, language: language, running: $running, done: done))
        } else { content }
    }
}

@available(iOS 18.0, *)
private struct OnDeviceTranslator: ViewModifier {
    let text: String
    let language: Locale.Language?
    @Binding var running: Bool
    let done: (String?) -> Void
    @State private var configuration: TranslationSession.Configuration?
    func body(content: Content) -> some View {
        content
            .onChange(of: running) { _, on in
                guard on else { return }
                guard let language, !text.isEmpty else { running = false; done(nil); return }
                if configuration == nil { configuration = .init(source: language, target: Locale.Language(identifier: "en")) }
                else { configuration?.invalidate() }
            }
            .translationTask(configuration) { session in
                let result = try? await session.translate(text).targetText
                await MainActor.run {
                    guard running else { return }
                    running = false
                    let value = result?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    done(value.isEmpty ? nil : value)
                }
            }
    }
}
