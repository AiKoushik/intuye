import Foundation
import IntuyeKit

/// First-party, anonymous usage events (see docs/13-analytics-and-privacy.md).
/// A random install id made here and kept only on this iPhone groups events. No account, text, audio or
/// location is ever sent, and the server drops any event or detail not on its list. Learners can turn it off.
@MainActor
@Observable
final class Analytics {
    var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "analyticsEnabled")
            if !enabled { pending.removeAll() }
        }
    }

    private var pending: [AnalyticsEventIn] = []
    private let installId: String
    private let api: APIClient
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    init(api: APIClient) {
        self.api = api
        enabled = UserDefaults.standard.object(forKey: "analyticsEnabled") as? Bool ?? true
        if let id = UserDefaults.standard.string(forKey: "installId") {
            installId = id
        } else {
            installId = UUID().uuidString.lowercased()
            UserDefaults.standard.set(installId, forKey: "installId")
        }
    }

    func track(_ name: String, _ detail: String? = nil) {
        guard enabled else { return }
        pending.append(AnalyticsEventIn(name: name, detail: detail, at: LCDate.string(.now)))
        if pending.count >= 20 { Task { await flush() } }
    }

    /// Sends what's waiting, 50 at a time. Kept for later if offline, capped so it can't grow without bound.
    func flush() async {
        while enabled, !pending.isEmpty {
            let batch = Array(pending.prefix(50))
            do {
                try await api.sendEvents(AnalyticsBatch(installId: installId, platform: "ios", appVersion: version, events: batch))
                pending.removeFirst(min(batch.count, pending.count))
            } catch {
                if pending.count > 200 { pending.removeFirst(pending.count - 200) }
                return
            }
        }
    }
}
