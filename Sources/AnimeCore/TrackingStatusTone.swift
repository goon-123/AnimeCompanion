import Foundation

/// One list-status palette for every place a series appears: Explore,
/// search, My Library and series details. AniList and MangaBaka statuses map
/// onto the same tones, so Watching and Reading share a colour, as do the two
/// Completed and Dropped states. The app gives each tone its colour and icon.
public enum TrackingStatusTone: String, CaseIterable, Sendable {
    /// Watching or reading (yellow).
    case active
    /// Rewatching or rereading: the active colour with its own icon.
    case repeating
    /// Planning, plan to read or considering.
    case planned
    case paused
    /// Completed (green).
    case completed
    /// Dropped (red).
    case dropped
    /// Not on a list, or a status this app does not know.
    case untracked

    public init(_ status: LibraryStatus?) {
        switch status {
        case .watching: self = .active
        case .rewatching: self = .repeating
        case .planning: self = .planned
        case .paused: self = .paused
        case .completed: self = .completed
        case .dropped: self = .dropped
        case nil: self = .untracked
        }
    }

    /// A MangaBaka library state such as "reading" or "plan_to_read".
    public init(reading state: String?) {
        switch state.flatMap(MangaBakaReadingStatus.init(rawValue:)) {
        case .reading: self = .active
        case .rereading: self = .repeating
        case .planToRead, .considering: self = .planned
        case .paused: self = .paused
        case .completed: self = .completed
        case .dropped: self = .dropped
        case nil: self = .untracked
        }
    }

    /// The All tab's status filter. "All" spans every tone, so it has none.
    public init?(_ status: CombinedLibraryStatus) {
        switch status {
        case .all: return nil
        case .active: self = .active
        case .planned: self = .planned
        case .completed: self = .completed
        case .paused: self = .paused
        case .dropped: self = .dropped
        }
    }

    /// Whether the series is being watched or read now, in any form.
    public var isActive: Bool { self == .active || self == .repeating }
}
