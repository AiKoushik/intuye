import Foundation

// Shared by the app and the widget extension (IntuyeWidgets): what the widgets and controls show, and the links
// they open. The app writes the snapshot into the shared app group; the extension only reads it.

/// What the Today widget and the capture control show.
struct WidgetSnapshot: Codable, Equatable {
    var wordsDue: Int
    var nextScene: String?
    var nextSceneAt: Date?
    var captureOn: Bool
    var sentencesToday: Int
    var updated: Date

    static let empty = WidgetSnapshot(wordsDue: 0, nextScene: nil, nextSceneAt: nil, captureOn: false, sentencesToday: 0, updated: .distantPast)
    static let sample = WidgetSnapshot(wordsDue: 7, nextScene: "At the dentist", nextSceneAt: Date().addingTimeInterval(26 * 3600),
                                       captureOn: true, sentencesToday: 12, updated: Date())

    /// The app group both targets share (Info.plist `LCAppGroup`). A build signed without the app group, such as a
    /// sideloaded one, gets nil, and the widgets show their empty state.
    static var store: UserDefaults? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "LCAppGroup") as? String, !group.isEmpty,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else { return nil }
        return UserDefaults(suiteName: group)
    }

    static func load() -> WidgetSnapshot? {
        store?.data(forKey: "widget.snapshot").flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.store?.set(data, forKey: "widget.snapshot")
    }
}

/// intuye:// links the widgets, controls and Live Activity open.
enum IntuyeLink: String, CaseIterable {
    case talk, review, today
    case captureOn = "capture/on"
    case captureOff = "capture/off"

    var url: URL { URL(string: "intuye://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == "intuye", let host = url.host() else { return nil }
        let path = ([host] + url.pathComponents.filter { $0 != "/" }).joined(separator: "/")
        self.init(rawValue: path)
    }
}
