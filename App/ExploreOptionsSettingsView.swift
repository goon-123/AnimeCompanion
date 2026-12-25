import SwiftUI
import AnimeCore

struct ExploreOptionsSettingsView: View {
    var body: some View {
        Form {
            Section("Layout") {
                NavigationLink("Explore design") { ExploreDesignSettingsView() }
                NavigationLink("Anime rows & widgets") { ExploreCustomizationView(surface: .animePage) }
                NavigationLink("Manga & Novel rows") { ExploreCustomizationView(surface: .readingPage) }
                NavigationLink("Discovery shelves") { ExploreCustomizationView(surface: .discovery) }
                NavigationLink("Mixed poster grid") { ExploreCustomizationView(surface: .grid) }
            }
            Section("Anime") {
                PageLink("Browse seasons") { ExploreSeasonPickerView() }
                NavigationLink("Dub & library filters") { DubFiltersView() }
                NavigationLink("Poster display") { DisplayOptionsView(scope: .explore) }
            }
        }.navigationTitle("Explore settings").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ExploreSeasonPickerView: View {
    @State private var selection = SeasonSelection.current()
    var body: some View {
        Form {
            Picker("Season", selection: $selection.season) {
                ForEach(AnimeSeason.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Stepper("Year \(String(selection.year))", value: $selection.year, in: 1960...2100)
            NavigationLink("Browse \(selection.label)", value: DiscoveryRoute(category: .seasonal, selection: selection))
        }.navigationTitle("Browse seasons").navigationBarTitleDisplayMode(.inline)
    }
}
