import AVFoundation
import CryptoKit
import EventKit
import Foundation
import IntuyeKit
import UserNotifications

/// Reads upcoming event titles on device; only title + start time are sent to the server.
struct CalendarService {
    func upcomingEvents(days: Int = 14) async throws -> [CalendarEventUpload] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { return [] }
        let start = Date(), end = start.addingTimeInterval(Double(days) * 86400)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { !$0.isAllDay && !($0.title ?? "").isEmpty }
            .prefix(20)
            .map { CalendarEventUpload(title: $0.title ?? "", startsAt: $0.startDate) }
    }
}

/// Speaks target-language lines with the variety's voice (from the server's language pack).
@MainActor
/// Voice settings the learner picks on Say: replies read aloud, hands-free, and speed.
enum VoiceSettings {
    static let rates: [Double] = [0.75, 1, 1.25]
    static var autoSpeak: Bool { UserDefaults.standard.object(forKey: "voice.autoSpeak") as? Bool ?? true }
    static var handsFree: Bool { UserDefaults.standard.bool(forKey: "voice.handsFree") }
    static var rate: Double { let r = UserDefaults.standard.double(forKey: "voice.rate"); return r == 0 ? 1 : r }
}

final class Speaker {
    private let synth = AVSpeechSynthesizer()

    /// Speaks now, cutting off anything already playing. `voice` is a BCP-47 language like "es-MX".
    func say(_ text: String, voice: String, slow: Bool = false) {
        synth.stopSpeaking(at: .immediate)
        queue(text, voice: voice, slow: slow)
    }

    /// Speaks after whatever is playing, for a reply that arrives sentence by sentence.
    func queue(_ text: String, voice: String, slow: Bool = false) {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !voice.isEmpty, !line.isEmpty else { return }
        let u = AVSpeechUtterance(string: line)
        let base = voice.split(separator: "-").first.map(String.init) ?? voice
        u.voice = AVSpeechSynthesisVoice(language: voice)
            ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix(base) }
        u.rate = Float((slow ? 0.38 : 0.47) * VoiceSettings.rate)
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
    var isSpeaking: Bool { synth.isSpeaking }

    /// Returns once nothing is being spoken, or after `limit`.
    func waitUntilIdle(limit: Duration = .seconds(20)) async {
        let clock = ContinuousClock(), start = clock.now
        try? await Task.sleep(for: .milliseconds(150))
        while synth.isSpeaking && clock.now - start < limit { try? await Task.sleep(for: .milliseconds(120)) }
    }
}

/// Splits streamed text into finished sentences and the part still being written.
func finishedSentences(_ text: String) -> (done: [String], rest: String) {
    var done: [String] = [], current = ""
    let enders: Set<Character> = [".", "!", "?", "…"]
    var pending = false
    for ch in text {
        if pending && ch.isWhitespace {
            done.append(current.trimmingCharacters(in: .whitespaces)); current = ""; pending = false; continue
        }
        current.append(ch)
        if enders.contains(ch) { pending = true } else if !"\"»”)".contains(ch) { pending = false }
    }
    return (done, current)
}

/// Local notifications. The server plans them (budget, quiet hours, one an hour, a reason on each);
/// this only asks permission and mirrors the plan into the system's schedule.
struct NotificationScheduler {
    static let prefix = "plan-"

    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func apply(_ plan: NotificationPlan) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) || $0.hasPrefix("scene-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for n in plan.notifications {
            guard let fire = LCDate.parse(n.fireAt), fire > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title = n.title
            content.body = n.body
            content.subtitle = n.why
            content.sound = .default
            content.threadIdentifier = n.kind
            content.userInfo = ["kind": n.kind, "scenario_id": n.scenarioId ?? ""]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: Self.prefix + n.id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}

enum Nonce {
    static func random() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString().replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
    }

    static func sha256(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
}
