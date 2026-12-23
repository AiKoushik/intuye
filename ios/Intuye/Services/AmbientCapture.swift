import Foundation
import IntuyeKit

/// Ambient capture: transcribes your sentences on-device during the windows you choose and queues the text.
/// It never listens inside a never-record place (H7), and with a voiceprint set up it keeps only the learner's own
/// sentences (H6, OwnVoice). P2 hardening still to do: long-run background survival checks.
@MainActor
@Observable
final class AmbientCapture {
    enum Mode: String, CaseIterable, Identifiable {
        case off, windows, always
        var id: String { rawValue }
        var label: String { ["off": "Off", "windows": "During my windows", "always": "Always"][rawValue]! }
    }

    var mode: Mode = Mode(rawValue: UserDefaults.standard.string(forKey: "captureMode") ?? "off") ?? .off {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "captureMode"); Task { await reconcile() } }
    }
    /// Capture windows as hour ranges, e.g. [9..<12, 18..<21].
    var windows: [Range<Int>] = [9..<12, 18..<21]
    private(set) var sentencesToday = 0
    private(set) var isListening = false
    /// Whether the current listening session checks voices (it started with the filter on and set up).
    private(set) var isFilteringVoices = false
    private(set) var lastError: String?
    var isPausedForHoldToTalk = false
    /// Set by the app: the never-record place the phone is in right now, if any.
    var placeCheck: (@MainActor () -> NeverRecordPlace?)?

    private let transcriber: LiveTranscriber
    private let queue: OfflineQueue
    private let api: APIClient
    private var ticker: Task<Void, Never>?
    private let activity = CaptureActivityController()
    let ownVoice: OwnVoice
    let pendant: PendantMic
    /// Whether the current listening session uses a pendant's microphone (H10).
    private(set) var isUsingPendant = false

    init(transcriber: LiveTranscriber, api: APIClient, ownVoice: OwnVoice, pendant: PendantMic) {
        self.transcriber = transcriber
        self.api = api
        self.ownVoice = ownVoice
        self.pendant = pendant
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.queue = OfflineQueue(fileURL: dir.appendingPathComponent("capture-queue.json"))
        self.sentencesToday = UserDefaults.standard.integer(forKey: Self.todayKey)
    }

    private static var todayKey: String { "sentences-" + ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate]) }

    func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                await self?.reconcile()
                await self?.flush()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    var shouldListen: Bool {
        guard !isPausedForHoldToTalk, placeCheck?() == nil else { return false }
        switch mode {
        case .off: return false
        case .always: return true
        case .windows:
            let hour = Calendar.current.component(.hour, from: Date())
            return windows.contains { $0.contains(hour) }
        }
    }

    func reconcile() async {
        if shouldListen && !isListening {
            // A connected pendant takes over from the iPhone's microphone. The voiceprint was learned through the
            // phone, so the own-voice filter only checks phone audio for now.
            let external = pendant.isStreaming ? pendant.audio : nil
            let sink = ownVoice.isActive && external == nil ? VoiceFrameSink() : nil
            transcriber.onFinal = { [weak self] sentence, start, end in
                self?.heard(sentence, frames: sink?.frames(from: start, to: end))
            }
            do {
                // Ambient capture hears the learner's own language.
                try await transcriber.start(locale: Locale(identifier: "en-US"), continuous: true, voice: sink, external: external)
                isListening = true; isFilteringVoices = sink != nil; isUsingPendant = external != nil; lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
        } else if !shouldListen && isListening {
            await transcriber.stop()
            transcriber.onFinal = nil
            isListening = false; isUsingPendant = false
        }
        publish()
    }

    /// Starts listening again, e.g. after the own-voice filter was turned on, off or set up.
    func restart() async {
        if isListening {
            await transcriber.stop()
            transcriber.onFinal = nil
            isListening = false; isUsingPendant = false
        }
        await reconcile()
    }

    /// Widgets, the capture control and the Live Activity show what capture is doing.
    private func publish() {
        WidgetSync.capture(on: mode != .off, sentences: sentencesToday)
        activity.update(listening: isListening, mode: mode.rawValue, sentences: sentencesToday)
    }

    /// A finished sentence. With the filter on, someone else's voice is set aside instead of kept.
    private func heard(_ sentence: String, frames: [VoiceFrame]?) {
        guard sentence.split(separator: " ").count >= 2 else { return }  // skip "um", "okay"
        if let frames, ownVoice.isActive {
            let (verdict, print) = ownVoice.judge(frames)
            guard verdict.keep else {
                ownVoice.skip(sentence, at: Date(), print: print, score: verdict.score)
                return
            }
        }
        keep(sentence, spokenAt: Date())
    }

    /// Queues a sentence for upload: one just heard, or one rescued from the skipped list ("That was me").
    func keep(_ sentence: String, spokenAt: Date) {
        sentencesToday += 1
        UserDefaults.standard.set(sentencesToday, forKey: Self.todayKey)
        publish()
        Task { await queue.append(UtteranceUpload(text: sentence, spokenAt: spokenAt)) }
    }

    func flush() async {
        let api = self.api
        await queue.flush { batch in _ = try await api.upload(batch) }
    }

    /// "Forget last N minutes": removes queued text locally and stored moments on the server.
    func forget(minutes: Int) async throws -> Int {
        await queue.forget(minutes: minutes)
        return try await api.forget(minutes: minutes)
    }
}
