import ActivityKit
import Foundation
import IntuyeKit
import WidgetKit

/// Keeps the widgets, the capture control and the capture Live Activity in step with the app.
/// Writes WidgetSnapshot (ios/Shared) into the shared app group and asks WidgetKit to redraw.
@MainActor
enum WidgetSync {
    static func today(_ t: TodayDTO) {
        var s = WidgetSnapshot.load() ?? .empty
        s.wordsDue = t.wordsReady.count
        s.nextScene = t.nextScenario?.title
        s.nextSceneAt = LCDate.parse(t.nextScenario?.startsAt)
        write(s, controls: false)
    }

    static func capture(on: Bool, sentences: Int) {
        var s = WidgetSnapshot.load() ?? .empty
        s.captureOn = on
        s.sentencesToday = sentences
        write(s, controls: true)
    }

    private static func write(_ new: WidgetSnapshot, controls: Bool) {
        guard WidgetSnapshot.store != nil else { return }  // built without the app group (e.g. sideloaded)
        let old = WidgetSnapshot.load()
        var s = new
        s.updated = old?.updated ?? .distantPast
        guard s != old else { return }
        s.updated = .now
        s.save()
        WidgetCenter.shared.reloadAllTimelines()
        if controls { ControlCenter.shared.reloadControls(ofKind: "IntuyeCapture") }
    }
}

/// The capture Live Activity: starts when capture starts listening, counts sentences, ends when it stops.
@MainActor
final class CaptureActivityController {
    private var activity: Activity<CaptureActivityAttributes>?
    private var shown: Int?

    func update(listening: Bool, mode: String, sentences: Int) {
        let state = CaptureActivityAttributes.ContentState(sentences: sentences)
        if listening {
            if let activity {
                guard shown != sentences else { return }  // reconcile runs every minute; only push real changes
                shown = sentences
                Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                // Only works while the app is in front; from the background this quietly does nothing.
                activity = try? Activity.request(attributes: CaptureActivityAttributes(mode: mode),
                                                 content: ActivityContent(state: state, staleDate: nil))
                shown = sentences
            }
        } else if let ending = activity {
            activity = nil; shown = nil
            Task { await ending.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate) }
        }
    }
}
