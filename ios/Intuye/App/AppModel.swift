import Foundation
import IntuyeKit
import SwiftUI

/// One shared model: session state, the API client and platform services. Injected via the environment.
@MainActor
@Observable
final class AppModel {
    enum Phase { case launching, onboarding, signedIn }

    var phase: Phase = .launching
    var me: MeDTO?
    var selectedTab: AppTab = .today
    /// Bumped when data other tabs show has changed (new batch, scene created...).
    var refreshToken = 0
    /// Bumped by Siri, the Action Button or a control: Say starts listening hands-free.
    var talkRequest = 0
    /// Bumped by Siri or a control: the review session opens.
    var reviewRequest = 0
    /// Opens a 60 second review (the Speed round perk's "Try it").
    var speedReviewRequest = 0
    /// Opens the lifeline and starts it (Siri, Shortcuts, the Action Button).
    var lifelineRequest = 0
    /// The live lifeline (R4): "how do I say ..." answered in your earbuds.
    @ObservationIgnored lazy var lifeline = Lifeline(app: self)
    private var pendingLink: URL?

    let api: APIClient
    let attest: AttestService
    let transcriber = LiveTranscriber()
    /// The own-voice filter's voiceprint and settings (H6). Stays on this iPhone.
    let ownVoice = OwnVoice()
    /// A pendant microphone over Bluetooth, when one is connected (H10).
    let pendant = PendantMic()
    let capture: AmbientCapture
    let neverRecord = NeverRecordPlaces()
    let speaker = Speaker()
    let calendar = CalendarService()
    var notifications = NotificationScheduler()
    let reviewQueue: ReviewQueue
    let analytics: Analytics
    let skills = SkillStore()

    /// The server's languages (cached for offline). Screens read the learner's language and variety from here.
    var languages: LanguageCatalog? = LanguageCatalog.cached()
    var dialect: String { me?.settings.dialect ?? lang.defaultVariety }
    var lang: LanguageInfo { (languages ?? LanguageCatalog(default: "", languages: [])).language(forVariety: me?.settings.dialect) }
    var variety: VarietyInfo { (languages ?? LanguageCatalog(default: "", languages: [])).variety(dialect) }
    /// Voice for target-language speech, e.g. "es-MX".
    var tts: String { variety.tts }
    /// Speech recognition: the target language, or the learner's own (English) when `target` is false.
    func sttLocale(target: Bool) -> Locale { Locale(identifier: target ? variety.stt : "en-US") }

    func loadLanguages() async {
        if let c = try? await api.languages() { languages = c; c.cache() }
    }
    var firstName: String? { me?.user.displayName?.split(separator: " ").first.map(String.init) }

    init() {
        let baseURL = ServerConfig.current  // the built-in server, or the one chosen in Server (ServerSheet)
        attest = AttestService(baseURL: baseURL)
        api = APIClient(baseURL: baseURL, tokens: KeychainStore(), signer: attest)
        capture = AmbientCapture(transcriber: transcriber, api: api, ownVoice: ownVoice, pendant: pendant)
        analytics = Analytics(api: api)
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        reviewQueue = ReviewQueue(fileURL: support.appendingPathComponent("review-queue.json"))
        // Capture never listens inside a never-record place, and re-checks when you enter or leave one.
        let places = self.neverRecord, capture = self.capture
        capture.placeCheck = { [weak places] in places?.current }
        places.onChange = { [weak capture] in Task { await capture?.reconcile() } }
        // Switch microphones when a pendant starts or stops streaming.
        pendant.onChange = { [weak capture] in Task { await capture?.restart() } }
    }

    /// On launch and whenever the app comes back: replay offline reviews, then refresh the notification plan.
    func syncOffline() async {
        guard phase == .signedIn else { return }
        let sent = await reviewQueue.flush { r in _ = try await self.api.replay(r) }
        await analytics.flush()
        if sent > 0 { refreshToken += 1 }
        await syncNotifications()
    }

    /// Replaces every planned local notification with the server's plan (budget, quiet hours and spacing applied there).
    func syncNotifications() async {
        guard let plan = try? await api.notificationPlan() else { return }
        await notifications.apply(plan)
    }

    func boot() async {
        await api.onSignedOut { Task { @MainActor in self.signedOut() } }
        await api.onXP { award in Task { @MainActor in self.skills.received(award, api: self.api) } }
        await loadLanguages()
        guard await api.isSignedIn else { phase = .onboarding; return }
        phase = .signedIn
        await loadMe()
        await skills.load(api)
        await neverRecord.start()
        pendant.resume()
        capture.startTicker()
        await syncOffline()
        if let url = pendingLink { pendingLink = nil; open(url) }
    }

    /// intuye:// links from the widgets, controls and Live Activity (ios/Shared/WidgetSnapshot.swift).
    func open(_ url: URL) {
        guard let link = IntuyeLink(url: url) else { return }
        guard phase == .signedIn else { pendingLink = url; return }  // opened cold: handled once boot has signed in
        switch link {
        case .talk: selectedTab = .say; talkRequest += 1
        case .review: reviewRequest += 1
        case .today: selectedTab = .today
        case .captureOn: if capture.mode == .off { capture.mode = .windows }
        case .captureOff: capture.mode = .off
        }
    }

    func loadMe() async {
        if let me = try? await api.me() {
            self.me = me
        }
    }

    func didSignIn() async {
        await skills.load(api)
        analytics.track("onboarding_done")
        phase = .signedIn
        await loadMe()
        await neverRecord.start()
        capture.startTicker()
        await syncOffline()
    }

    func signedOut() {
        me = nil
        capture.mode = .off
        phase = .onboarding
    }

    func signOut() async {
        await api.signOut()
        ownVoice.delete()  // the next person to sign in on this iPhone shouldn't inherit a voiceprint
        signedOut()
    }

    /// Hold-to-talk borrows the mic from ambient capture and gives it back afterwards.
    func holdToTalkBegan() async {
        capture.isPausedForHoldToTalk = true
        await capture.reconcile()
    }

    func holdToTalkEnded() async {
        capture.isPausedForHoldToTalk = false
        await capture.reconcile()
    }

    /// Tap to talk: listens until the speaker pauses for a moment, then gives back the sentence.
    func listenOnce(target: Bool) async throws -> String {
        await holdToTalkBegan()
        defer { Task { await self.holdToTalkEnded() } }
        if transcriber.isRunning { _ = await transcriber.stop() }
        try await transcriber.start(locale: sttLocale(target: target))
        let clock = ContinuousClock(), start = clock.now
        var last = "", changed = clock.now
        listening = true
        defer { listening = false }
        while transcriber.isRunning && listening && clock.now - start < .seconds(20) {
            try? await Task.sleep(for: .milliseconds(150))
            if transcriber.text != last { last = transcriber.text; changed = clock.now }
            if !last.isEmpty && clock.now - changed > .milliseconds(1300) { break }  // a pause: they're done
        }
        return await transcriber.stop().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Ends a tap-to-talk early (tapping the mic again).
    var listening = false
}

enum AppTab: Hashable { case today, say, scenes, progress }
