import ActivityKit
import Foundation

/// The Live Activity while capture is listening: on the Lock Screen and in the Dynamic Island.
/// Started and updated by the app (CaptureActivityController), drawn by the widget extension.
struct CaptureActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var sentences: Int
    }
    /// "windows" or "always".
    var mode: String
}
