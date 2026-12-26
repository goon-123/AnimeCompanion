import Foundation

public enum DeviceSyncLocation: String, Sendable {
    case automatic, folder
    /// A secret gist in the person's own GitHub account. Works however the app is signed.
    case github
    /// Existing folder connections remain selected across this upgrade. An
    /// automatic connection never substitutes a local Documents directory.
    public static func restored(saved: String?, hasFolderBookmark: Bool) -> Self? {
        if saved == Self.automatic.rawValue { return .automatic }
        if saved == Self.github.rawValue { return .github }
        return hasFolderBookmark ? .folder : nil
    }
}
