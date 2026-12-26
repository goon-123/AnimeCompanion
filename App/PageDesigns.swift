import SwiftUI
import AnimeCore

// The pages that come in several designs, all in one place in Settings. Each
// page also has its own choice where it is used.

struct PageDesignsSettingsView: View {
    @AppStorage(SeasonTilesLook.storageKey) private var seasons = ""
    @AppStorage(HomePictureLook.storageKey) private var picture = ""
    var body: some View {
        Form {
            SourcePageLookSection()
            Section {
                Picker("Tiles", selection: Binding(get: { SeasonTilesLook(saved: seasons) }, set: { seasons = $0.rawValue })) {
                    ForEach(SeasonTilesLook.allCases, id: \.self) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("settings-season-tiles")
            } header: { Text("Season tiles on Explore") } footer: {
                Text("Winter, spring, summer and fall beside TV shows, movies, online and specials, on the iPhone's Anime page. Also in that page's … menu.")
            }
            Section {
                Picker("Manga & novels", selection: Binding(get: { HomePictureLook(saved: picture) }, set: { picture = $0.rawValue })) {
                    ForEach(HomePictureLook.allCases, id: \.self) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("settings-home-picture")
            } header: { Text("Home's picture") } footer: {
                Text("On iPhone. Anime always fills the screen. Also in Home's … menu.")
            }
        }.navigationTitle(SettingsPage.pageDesigns.title).navigationBarTitleDisplayMode(.inline)
    }
}

/// The source page's design, in Settings and in a source's own settings.
struct SourcePageLookSection: View {
    @AppStorage(SourcePageLook.storageKey) private var saved = ""
    var body: some View {
        Section {
            Picker("Page style", selection: SourcePageLook.binding($saved)) {
                ForEach(SourcePageLook.allCases, id: \.self) { Text($0.title).tag($0) }
            }.accessibilityIdentifier("settings-source-look")
        } header: { Text("Source page") } footer: { Text("How every source's own page looks. It changes right away.") }
    }
}

extension SourcePageLook {
    @MainActor static func current(_ saved: String) -> SourcePageLook { SourcePageLook(saved: saved, in: PhoneDesign.isOn ? .phone : .tablet) }
    @MainActor static func binding(_ saved: Binding<String>) -> Binding<SourcePageLook> {
        Binding(get: { current(saved.wrappedValue) }, set: { saved.wrappedValue = $0.rawValue })
    }
}

/// A design to pick inside a page's … menu.
struct LookMenu<Look: Hashable>: View {
    let title: String
    let symbol: String
    let looks: [Look]
    let name: (Look) -> String
    @Binding var selection: Look
    let identifier: String
    var body: some View {
        Menu {
            Picker(title, selection: $selection) { ForEach(looks, id: \.self) { Text(name($0)).tag($0) } }.pickerStyle(.inline).labelsHidden()
        } label: { Label(title, systemImage: symbol) }.accessibilityIdentifier(identifier)
    }
}
