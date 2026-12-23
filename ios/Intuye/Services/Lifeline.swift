import Foundation
import IntuyeKit

/// The live lifeline (R4). While it's on, Intuye listens for "how do I say ..." in the learner's own language and
/// says the answer quietly in their earbuds. The fastest source wins: a saved phrase, Apple's on-device model, then
/// the coach. The coach is still asked when online, so the phrase becomes something to review later.
@MainActor
@Observable
final class Lifeline {
    struct Answer: Identifiable, Equatable {
        let id = UUID()
        let asked: String
        let said: String
        let source: String        // "phrasebook", "device" or "server"
        let seconds: Double
    }

    private(set) var isOn = false
    private(set) var isAnswering = false
    private(set) var answers: [Answer] = []
    private(set) var error: String?

    private weak var app: AppModel?

    init(app: AppModel) { self.app = app }

    func start() async {
        guard let app, !isOn else { return }
        error = nil
        await app.holdToTalkBegan()  // borrows the mic from ambient capture
        if app.transcriber.isRunning { _ = await app.transcriber.stop() }
        app.transcriber.onFinal = { [weak self] text, _, _ in self?.heard(text) }
        do {
            try await app.transcriber.start(locale: Locale(identifier: "en-US"), continuous: true)
            isOn = true
        } catch {
            app.transcriber.onFinal = nil
            self.error = error.localizedDescription
            await app.holdToTalkEnded()
        }
    }

    func stop() async {
        guard let app, isOn else { return }
        isOn = false
        app.transcriber.onFinal = nil
        _ = await app.transcriber.stop()
        await app.holdToTalkEnded()
    }

    private func heard(_ sentence: String) {
        guard let app, isOn, !isAnswering,
              let phrase = LifelineTrigger.phrase(in: sentence, language: app.lang.name) else { return }
        Task { await answer(phrase) }
    }

    /// Answers one request: the first source to reply is spoken, the coach is always told when it can be reached.
    func answer(_ phrase: String) async {
        guard let app else { return }
        isAnswering = true
        defer { isAnswering = false }
        let clock = ContinuousClock(), started = clock.now
        let tts = app.tts

        if let saved = Phrasebook.shared.entries.first(where: { $0.source.caseInsensitiveCompare(phrase) == .orderedSame }) {
            finish(phrase, saved.target, source: "phrasebook", after: clock.now - started, voice: tts)
            Task { _ = try? await app.api.coach(phrase, direction: .toTarget, source: "lifeline") }
            return
        }

        let useDevice = OnDeviceTranslator.isEnabled && OnDeviceTranslator.isReady(for: app.lang.code)
        let language = app.lang.name, variety = app.variety.label, api = app.api
        let winner = await withCheckedContinuation { (done: CheckedContinuation<(text: String, source: String)?, Never>) in
            let race = Race(done, entrants: useDevice ? 2 : 1)
            // The coach call is never cancelled, so the phrase is recorded even when the phone answered first.
            Task { @MainActor in
                let r = try? await api.coach(phrase, direction: .toTarget, source: "lifeline")
                race.offer(r.flatMap { $0.close.isEmpty ? nil : (text: $0.close, source: "server") })
            }
            if useDevice {
                Task { @MainActor in
                    let r = try? await OnDeviceTranslator.translate(phrase, language: language, variety: variety)
                    race.offer(r.flatMap { $0.intent == .toTarget ? (text: $0.close, source: "device") : nil })
                }
            }
        }
        guard let winner else {
            error = "Couldn't find it. Check your connection, or turn on Apple Intelligence for offline answers."
            app.speaker.say("Sorry, I couldn't get that one.", voice: "en-US")
            return
        }
        finish(phrase, winner.text, source: winner.source, after: clock.now - started, voice: tts)
    }

    private func finish(_ phrase: String, _ text: String, source: String, after: Duration, voice: String) {
        guard let app else { return }
        app.speaker.say(text, voice: voice)
        let seconds = Double(after.components.seconds) + Double(after.components.attoseconds) / 1e18
        answers.insert(Answer(asked: phrase, said: text, source: source, seconds: seconds), at: 0)
        if answers.count > 20 { answers.removeLast() }
        error = nil
        app.analytics.track("lifeline_used", source)
    }
}

/// Hands back the first useful answer, or nil once every entrant has failed.
private final class Race: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<(text: String, source: String)?, Never>?
    private var waiting: Int

    init(_ done: CheckedContinuation<(text: String, source: String)?, Never>, entrants: Int) {
        self.done = done; waiting = entrants
    }

    func offer(_ answer: (text: String, source: String)?) {
        lock.lock()
        waiting -= 1
        var finish: CheckedContinuation<(text: String, source: String)?, Never>?
        if answer != nil || waiting == 0 { finish = done; done = nil }
        lock.unlock()
        finish?.resume(returning: answer)
    }
}
