import Foundation

/// The look build 238 brought, turned on once for people who used the app
/// before it. My Library still offers lists instead of covers.
public enum DesignUpdate {
    public static let key = "design.update.238"

    public static func apply(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        for collection in SeriesCollection.allCases where collection.isLibrary {
            defaults.set(SeriesLayoutMode.grid.rawValue, forKey: collection.layoutKey)
        }
    }
}
