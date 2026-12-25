import Foundation

/// The look build 238 brought, turned on once for people who used the app
/// before it. Everything it changes stays a choice, in the page's own options:
/// Explore's other designs, and lists instead of covers in My Library.
public enum DesignUpdate {
    public static let key = "design.update.238"

    public static func apply(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        defaults.set(ExploreDesign.classic.rawValue, forKey: ExploreDesign.storageKey)
        for collection in SeriesCollection.allCases where collection.isLibrary {
            defaults.set(SeriesLayoutMode.grid.rawValue, forKey: collection.layoutKey)
        }
    }
}
