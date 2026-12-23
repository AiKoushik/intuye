import AppIntents
import Foundation

// Intents behind the Control Center, Lock Screen and Action Button controls. They're compiled into both the app
// and the widget extension, open the app and hand over to it through an intuye:// link, which the app handles in
// AppModel.open(_:). The Siri and Shortcuts intents with more behaviour live in Intuye/Intents/AppIntents.swift.

enum IntuyeAction: String, AppEnum {
    case talk, review

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let caseDisplayRepresentations: [IntuyeAction: DisplayRepresentation] = [.talk: "Talk", .review: "Review"]

    var link: IntuyeLink { self == .talk ? .talk : .review }
}

/// Opens Intuye on Say listening, or on today's review.
struct OpenIntuyeIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Intuye"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Action", default: .talk)
    var action: IntuyeAction

    init() {}
    init(_ action: IntuyeAction) { self.action = action }

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(action.link.url))
    }
}

/// Turns capture on (during your windows) or off. The microphone needs the app in the foreground to start.
struct CaptureToggleIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Capture sentences"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Capture on")
    var value: Bool

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent((value ? IntuyeLink.captureOn : .captureOff).url))
    }
}
