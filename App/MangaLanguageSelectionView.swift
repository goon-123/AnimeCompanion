import SwiftUI
import AnimeCore

/// Lets a person keep only the languages they read from a multi-language
/// extension, both before installing it and afterwards from its details.
struct MangaLanguageSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let languages: [String]
    let confirmTitle: String
    let onConfirm: (Set<String>?) -> Void
    @State private var selected: Set<String>

    init(name: String, languages: [String], initial: Set<String>?, confirmTitle: String, onConfirm: @escaping (Set<String>?) -> Void) {
        self.name = name; self.languages = languages; self.confirmTitle = confirmTitle; self.onConfirm = onConfirm
        _selected = State(initialValue: initial ?? Set(languages))
    }

    /// Install suggestion: the device's languages, else English, else everything.
    static func suggested(for languages: [String]) -> Set<String> {
        let preferred = Set(Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier } + ["en"])
        let matches = Set(languages.filter { code in
            preferred.contains(code) || preferred.contains(String(code.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? ""))
        })
        return matches.isEmpty ? Set(languages) : matches
    }

    static func label(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code.replacingOccurrences(of: "-", with: "_"))
            ?? Locale.current.localizedString(forLanguageCode: code) ?? code.uppercased()
    }

    private var sorted: [String] {
        languages.sorted { Self.label($0).localizedStandardCompare(Self.label($1)) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                Text(name).font(.headline)
                Text("This extension includes \(languages.count) languages. Each language you keep appears as its own source.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                ForEach(sorted, id: \.self) { code in
                    Button { toggle(code) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.label(code)).foregroundStyle(.primary)
                                Text(code.uppercased()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: selected.contains(code) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(code) ? Theme.accent : .secondary)
                                .font(.title3)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(selected.contains(code) ? .isSelected : [])
                        .accessibilityIdentifier("manga-language-\(code)")
                }
            } header: {
                HStack {
                    Text("Languages · \(selected.count) of \(languages.count)")
                    Spacer()
                    Button(selected.count == languages.count ? "Clear" : "Select all") {
                        selected = selected.count == languages.count ? [] : Set(languages)
                    }.font(.caption.weight(.semibold)).textCase(nil)
                }
            } footer: {
                Text("Multilingual sources are always kept. You can change languages later from the extension’s details.")
            }
        }
        .navigationTitle("Choose languages").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(confirmTitle) {
                    onConfirm(selected.count == languages.count ? nil : selected)
                    dismiss()
                }.disabled(selected.isEmpty).accessibilityIdentifier("manga-language-confirm")
            }
        }
    }

    private func toggle(_ code: String) {
        if selected.contains(code) { selected.remove(code) } else { selected.insert(code) }
    }
}
