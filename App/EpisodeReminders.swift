import SwiftUI
import UIKit
import UserNotifications
import AnimeCore

/// "Tell me when it airs": one notification for one episode, kept by the system
/// on this device. Nothing is sent anywhere.
@MainActor final class EpisodeReminders: NSObject, ObservableObject {
    static let shared = EpisodeReminders()
    /// Episodes with a reminder, by release, and when each one fires.
    @Published private(set) var pending: [String: Date] = [:]
    /// The series of a notification that was just tapped.
    @Published var opened: Int?
    enum Outcome { case set, removed, refused, tooLate }
    private static let prefix = "episode."
    /// UI tests never meet the system's permission question.
    private static let isPreview: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ui-") }
        #else
        return false
        #endif
    }()
    private var center: UNUserNotificationCenter { .current() }

    /// Called at launch, so a tap on a notification reaches the app.
    func start() {
        guard !Self.isPreview else { return }
        center.delegate = self
        Task { await load() }
    }
    private func load() async {
        let requests = await center.pendingNotificationRequests()
        pending = requests.reduce(into: [:]) { result, request in
            guard request.identifier.hasPrefix(Self.prefix), let time = request.content.userInfo["date"] as? Double else { return }
            result[String(request.identifier.dropFirst(Self.prefix.count))] = Date(timeIntervalSince1970: time)
        }
    }
    func toggle(_ event: ReleaseEvent) async -> Outcome {
        if pending[event.id] != nil {
            pending[event.id] = nil
            if !Self.isPreview { center.removePendingNotificationRequests(withIdentifiers: [Self.prefix + event.id]) }
            return .removed
        }
        guard let date = event.date, date > .now else { return .tooLate }
        if !Self.isPreview {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return .refused }
        }
        await schedule(event, at: date)
        return .set
    }
    func removeAll() {
        let ids = pending.keys.map { Self.prefix + $0 }
        pending = [:]
        if !Self.isPreview { center.removePendingNotificationRequests(withIdentifiers: ids) }
    }
    /// Moves a reminder along when its episode's time changed.
    func follow(_ events: [ReleaseEvent]) async {
        for event in events {
            guard let planned = pending[event.id], let date = event.date, event.certainty != .delayed, date > .now, abs(date.timeIntervalSince(planned)) >= 60 else { continue }
            await schedule(event, at: date)
        }
    }
    private func schedule(_ event: ReleaseEvent, at date: Date) async {
        pending[event.id] = date
        guard !Self.isPreview else { return }
        let content = UNMutableNotificationContent()
        content.title = event.anime.displayTitle
        content.body = "Episode \(event.episode)" + (event.kind == .dub ? " is out in English." : " is airing now.")
        content.sound = .default
        content.threadIdentifier = "anime-\(event.anime.id)"
        content.userInfo = ["anime": event.anime.id, "date": date.timeIntervalSince1970]
        // The moment itself, not the clock time, in case the phone changes time zone.
        let parts = Calendar.current.dateComponents([.timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
        let request = UNNotificationRequest(identifier: Self.prefix + event.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        do { try await center.add(request) } catch { pending[event.id] = nil }
    }
}

extension EpisodeReminders: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let anime = response.notification.request.content.userInfo["anime"] as? Int
        DispatchQueue.main.async {
            MainActor.assumeIsolated { EpisodeReminders.shared.opened = anime }
            completionHandler()
        }
    }
}

/// The bell beside an episode that has a time.
struct EpisodeReminderButton: View {
    @ObservedObject private var reminders = EpisodeReminders.shared
    let event: ReleaseEvent
    /// On a picture it needs its own dark ground.
    var onArtwork = false
    @State private var refused = false
    /// Only an episode still to come, at a time that is known, can be announced.
    static func offers(_ event: ReleaseEvent, at now: Date) -> Bool {
        guard let date = event.date, event.certainty != .delayed else { return false }
        return date > now
    }
    var body: some View {
        let on = reminders.pending[event.id] != nil
        Button { Task { if await reminders.toggle(event) == .refused { refused = true } } } label: {
            if onArtwork { SpotlightRound(symbol: on ? "bell.fill" : "bell", size: 44, onArtwork: true) }
            else {
                Image(systemName: on ? "bell.fill" : "bell").font(.body.weight(.medium)).foregroundStyle(on ? Theme.accent : Color.primary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
        }.buttonStyle(.plain).sensoryFeedback(.selection, trigger: on)
            .accessibilityLabel("Reminder for \(event.anime.displayTitle), episode \(event.episode)").accessibilityValue(on ? "On" : "Off")
            .accessibilityHint(on ? "Removes the notification" : "Sends a notification when it airs").accessibilityIdentifier("episode-reminder-\(event.id)")
            .alert("Notifications are off", isPresented: $refused) {
                Button("Open Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) } }
                Button("Not now", role: .cancel) {}
            } message: { Text("Allow notifications for AniNext in Settings to hear when an episode airs.") }
    }
}
