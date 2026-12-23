import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// P7 and H5: the Today widget (Home and Lock Screen), Control Center and Lock Screen controls, and the capture
// Live Activity. Calm and plain like the app (docs/research/ux): system type, one accent, no decoration.
// Data comes from WidgetSnapshot, which the app writes into the shared app group.

@main
struct IntuyeWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        TalkControl()
        ReviewControl()
        CaptureControl()
        CaptureLiveActivity()
    }
}

// MARK: Today widget

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// False when the app group isn't there (a build signed without it) or the app hasn't written anything yet.
    let hasData: Bool
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now, snapshot: .sample, hasData: true) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        // The app reloads the timeline whenever the numbers change; this refresh just keeps "in 2 hours" honest.
        completion(Timeline(entries: [entry()], policy: .after(.now.addingTimeInterval(30 * 60))))
    }

    private func entry() -> TodayEntry {
        let s = WidgetSnapshot.load()
        return TodayEntry(date: .now, snapshot: s ?? .empty, hasData: s != nil)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "IntuyeToday", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL((entry.snapshot.wordsDue > 0 ? IntuyeLink.review : .today).url)
        }
        .configurationDisplayName("Today")
        .description("Words to review and your next scene.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry
    private var s: WidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(s.wordsDue > 0 ? "\(s.wordsDue) words to review" : "Intuye", systemImage: "rectangle.stack")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(s.wordsDue)").font(.title3.weight(.semibold)).monospacedDigit()
                    Text("words").font(.caption2)
                }
            }
            .accessibilityLabel("\(s.wordsDue) words to review")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(s.wordsDue > 0 ? "\(s.wordsDue) words to review" : "No words due").font(.headline)
                if let scene = s.nextScene { Text(sceneLine(scene)).font(.caption).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                words
                Divider()
                scene
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                words
                Spacer(minLength: 0)
                if let next = s.nextScene { Text(sceneLine(next)).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: "rectangle.stack").font(.footnote).foregroundStyle(.tint)
            Text(entry.hasData ? "\(s.wordsDue)" : "Intuye").font(entry.hasData ? .largeTitle.weight(.semibold) : .title3.weight(.semibold)).monospacedDigit()
            Text(entry.hasData ? (s.wordsDue == 1 ? "word to review" : "words to review") : "Open Intuye").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var scene: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: "theatermasks").font(.footnote).foregroundStyle(.tint)
            Text(s.nextScene ?? "No scene coming up").font(.headline).lineLimit(2)
            if let at = s.nextSceneAt { Text(at, style: .relative).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func sceneLine(_ title: String) -> String {
        guard let at = s.nextSceneAt else { return title }
        return "\(title), \(at.formatted(.relative(presentation: .named)))"
    }
}

// MARK: Controls

struct TalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "IntuyeTalk") {
            ControlWidgetButton(action: OpenIntuyeIntent(.talk)) { Label("Talk", systemImage: "mic.fill") }
        }
        .displayName("Talk to your coach")
        .description("Opens Say and starts listening.")
    }
}

struct ReviewControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "IntuyeReview") {
            ControlWidgetButton(action: OpenIntuyeIntent(.review)) { Label("Review", systemImage: "rectangle.stack") }
        }
        .displayName("Review words")
        .description("Opens today's review.")
    }
}

struct CaptureValue: ControlValueProvider {
    var previewValue: Bool { false }
    func currentValue() async throws -> Bool { WidgetSnapshot.load()?.captureOn ?? false }
}

struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "IntuyeCapture", provider: CaptureValue()) { isOn in
            ControlWidgetToggle("Capture", isOn: isOn, action: CaptureToggleIntent()) { on in
                Label(on ? "On" : "Off", systemImage: on ? "waveform" : "waveform.slash")
            }
        }
        .displayName("Capture sentences")
        .description("Turns capture on during your windows, or off.")
    }
}

// MARK: Live Activity

struct CaptureLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CaptureActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "waveform").font(.title3).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Capturing").font(.headline)
                    Text(sentences(context.state.sentences)).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Link(destination: IntuyeLink.captureOff.url) { Text("Stop").font(.subheadline.weight(.semibold)) }
            }
            .padding(16)
            .activityBackgroundTint(nil)
            .widgetURL(IntuyeLink.today.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "waveform").foregroundStyle(.tint) }
                DynamicIslandExpandedRegion(.center) { Text("Capturing").font(.headline) }
                DynamicIslandExpandedRegion(.trailing) { Text("\(context.state.sentences)").monospacedDigit() }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(sentences(context.state.sentences)).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Link(destination: IntuyeLink.captureOff.url) { Text("Stop").font(.subheadline.weight(.semibold)) }
                    }
                }
            } compactLeading: {
                Image(systemName: "waveform").foregroundStyle(.tint)
            } compactTrailing: {
                Text("\(context.state.sentences)").monospacedDigit()
            } minimal: {
                Image(systemName: "waveform").foregroundStyle(.tint)
            }
            .widgetURL(IntuyeLink.today.url)
        }
    }

    private func sentences(_ n: Int) -> String { n == 1 ? "1 sentence today" : "\(n) sentences today" }
}
