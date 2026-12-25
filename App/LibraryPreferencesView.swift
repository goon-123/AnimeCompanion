import SwiftUI
import AnimeCore

struct LibraryPreferencesView: View {
    var body: some View {
        Form {
            ForEach(LibraryScope.allCases) { scope in
                Section(scope.label) {
                    if scope == .anime { LibraryDefaultPicker(scope: scope).settingsAnchor(.libraryStart) }
                    else { LibraryDefaultPicker(scope: scope) }
                }
            }
            Section {
                Text("Each library opens on its default status. You can browse another status at any time. Sort order and direction are saved separately for Anime, MangaBaka and All stories.")
            }.font(.subheadline).foregroundStyle(.secondary)
            SavedCategoryPreferenceSection()
        }.navigationTitle("Library defaults").navigationBarTitleDisplayMode(.inline)
    }
}

struct LibraryDefaultPicker: View {
    let scope: LibraryScope
    @AppStorage private var saved: String
    init(scope: LibraryScope) {
        self.scope = scope
        _saved = AppStorage(wrappedValue: scope.initialStatus, scope.defaultStatusKey)
    }
    var body: some View {
        Picker("Open library on", selection: $saved) {
            ForEach(scope.statuses) { Text($0.label).tag($0.id) }
        }.accessibilityIdentifier("library-default-" + scope.rawValue)
    }
}

