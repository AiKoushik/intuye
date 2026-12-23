import IntuyeKit
import SwiftUI

@MainActor
@Observable
final class SayModel {
    struct Item: Identifiable {
        let id = UUID()
        let result: CoachResult
        var revealed = false          // Try first perk
        var echo: PracticeResult?     // Echo perk
        var offline = false           // made on this iPhone because the coach couldn't be reached (P9)
    }
    var results: [Item] = []
    var draft = ""
    var busy = false
    var error: String?
    var listenTarget = false  // on-device speech is one language at a time; mixed sentences work best with English
    /// The reply as it streams in.
    var pendingSource = ""
    var pendingIntent: CoachIntent?
    var pendingText = ""
}

struct SayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = SayModel()
    @FocusState private var focused: Bool
    @State private var typing = false
    @AppStorage("voice.handsFree") private var handsFree = false
    @State private var showLifeline = false
    @AppStorage("voice.rate") private var rate = 1.0
    @AppStorage("voice.autoSpeak") private var autoSpeak = true
    @State private var visible = false
    @State private var speaking = false
    @State private var stopRequested = false

    private var emptyMessage: String {
        let tries = (app.lang.ui?.trySaying ?? []).map { "“\($0)”" }.joined(separator: " or ")
        let first = tries.components(separatedBy: " or ").first ?? ""
        return "Speak English, \(app.lang.name) or a mix" + (first.isEmpty ? "" : ". Try \(first)")
    }

    private var micMode: MicMode {
        if app.transcriber.isRunning { return .listening }
        if model.busy { return .thinking }
        if speaking { return .speaking }
        return .idle
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    if model.results.isEmpty && !model.busy {
                        EmptyState(message: emptyMessage, actionTitle: nil)
                    }
                    ForEach($model.results) { $item in
                        Group {
                            if item.result.intent == .ask { AnswerCard(result: item.result) } else { ResultCard(item: $item) }
                        }
                        .id(item.id)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    if model.busy || app.transcriber.isRunning {
                        PendingCard(source: app.transcriber.isRunning ? app.transcriber.text : model.pendingSource,
                                    intent: model.pendingIntent,
                                    live: app.skills.mode("try_first") && model.pendingIntent == .toTarget ? "" : model.pendingText)
                            .id("pending")
                    }
                    if let e = model.error { ErrorBanner(message: e) { Task { await send(model.draft) } } }
                }
                .padding(.horizontal, Space.margin)
                .padding(.bottom, Space.xl)
                .animation(reduceMotion ? nil : Motion.spring, value: model.results.count)
            }
            .onChange(of: model.results.count) { _, _ in
                if let last = model.results.last { withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            .onChange(of: model.pendingText) { _, _ in proxy.scrollTo("pending", anchor: .bottom) }
        }
        .background(LC.Color.canvas)
        .navigationTitle("Say")
        .onChange(of: app.talkRequest) { Task { await listen() } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("I'll speak", selection: $model.listenTarget) {
                        Text("English, or a mix").tag(false)
                        Text(app.lang.name).tag(true)
                    }
                    Toggle("Speak replies", isOn: $autoSpeak)
                } label: { Image(systemName: "globe").accessibilityLabel("Voice options") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { PhrasebookView() } label: { Image(systemName: "star").accessibilityLabel("Phrasebook") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { LifelineView() } label: { Image(systemName: "airpods").accessibilityLabel("Lifeline") }
            }
        }
        .onChange(of: app.lifelineRequest) { showLifeline = true }
        .navigationDestination(isPresented: $showLifeline) { LifelineView(startNow: true) }
        .safeAreaInset(edge: .bottom) { voiceBar }
        .onAppear { visible = true }
        .onDisappear { visible = false; app.speaker.stop(); app.listening = false }  // hands-free stays on as a setting, but never listens off screen
    }

    // MARK: The voice bar: a big mic first, typing second

    private var voiceBar: some View {
        VStack(spacing: Space.m) {
            if typing {
                HStack(spacing: Space.s) {
                    TextField("Type", text: $model.draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { Task { await send(model.draft) } }
                        .padding(.horizontal, Space.l).padding(.vertical, 12)
                        .background(LC.Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LC.Color.borderStrong, lineWidth: 1))
                    Button { Task { await send(model.draft) } } label: { Image(systemName: "arrow.up").font(.headline) }
                        .buttonStyle(.lcPrimary).frame(width: 52)
                        .disabled(model.draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel("Send")
                }
            }
            HStack(alignment: .center) {
                VoiceChip(symbol: handsFree ? "infinity" : "hand.raised", text: "Hands-free", on: handsFree) {
                    handsFree.toggle()
                    if handsFree && micMode == .idle { Task { await listen() } }
                }
                .accessibilityHint("Listens again after each reply")
                Spacer()
                BigMicButton(mode: micMode, level: app.transcriber.level,
                             onTap: { Task { await micTapped() } },
                             onHoldBegin: { Task { await holdBegan() } },
                             onHoldEnd: { Task { await holdEnded() } })
                Spacer()
                VStack(spacing: 6) {
                    VoiceChip(symbol: "gauge.with.dots.needle.33percent", text: "\(rate.formatted(.number.precision(.fractionLength(0...2))))×", on: rate != 1) {
                        let rates = VoiceSettings.rates
                        rate = rates[((rates.firstIndex(of: rate) ?? 1) + 1) % rates.count]
                    }
                    .accessibilityLabel("Speaking speed \(rate.formatted())")
                    VoiceChip(symbol: "keyboard", text: "Type", on: typing) { typing.toggle(); focused = typing }
                }
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.m)
        .background(LC.Color.canvas.opacity(0.96))
        .overlay(alignment: .top) { Rectangle().fill(LC.Color.hairline).frame(height: 1) }
    }

    // MARK: Talking

    private func micTapped() async {
        switch micMode {
        case .listening: app.listening = false  // send what's been said
        case .speaking: app.speaker.stop(); stopRequested = true; await listen()  // barge in
        case .thinking: break
        case .idle: await listen()
        }
    }

    /// Tap to talk: listens until a pause, then sends.
    private func listen() async {
        focused = false
        app.speaker.stop()
        do {
            let heard = try await app.listenOnce(target: model.listenTarget)
            if heard.isEmpty { return }
            await send(heard)
        } catch { model.error = error.localizedDescription }
    }

    private func holdBegan() async {
        focused = false
        app.speaker.stop()
        await app.holdToTalkBegan()
        do { try await app.transcriber.start(locale: app.sttLocale(target: model.listenTarget)) }
        catch { model.error = error.localizedDescription; await app.holdToTalkEnded() }
    }

    private func holdEnded() async {
        let text = await app.transcriber.stop()
        await app.holdToTalkEnded()
        await send(text)
    }


    /// Streams the reply and speaks it a sentence at a time as it arrives.
    private func send(_ text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        model.busy = true; model.error = nil
        model.pendingSource = t; model.pendingIntent = nil; model.pendingText = ""
        stopRequested = false
        let veil = app.skills.mode("try_first")
        var spoken = 0, field = "", final: CoachResult?
        func voice(_ f: String) -> String { f == "close" && model.pendingIntent == .toTarget ? app.tts : "en-US" }
        func speakable() -> Bool { VoiceSettings.autoSpeak && !(veil && model.pendingIntent == .toTarget) && !stopRequested }
        do {
            for try await ev in app.api.coachStream(t) {
                switch ev {
                case .intent(let i): model.pendingIntent = i
                case .partial(let f, let text):
                    if f != field { field = f; spoken = 0 }
                    model.pendingText = text
                    let (done, _) = finishedSentences(text)
                    if speakable() {
                        for line in done.dropFirst(spoken) { app.speaker.queue(line, voice: voice(f)); speaking = true }
                    }
                    spoken = done.count
                case .done(let r): final = r
                }
            }
            model.busy = false
            guard let r = final else { return }
            model.pendingIntent = r.intent
            let f = r.intent == .ask ? "answer" : "close"
            let full = (r.intent == .ask ? r.answer : r.close) ?? ""
            if speakable() {
                // whatever wasn't spoken while streaming (the whole thing if the stream gave no partials)
                let (done, rest) = finishedSentences(full)
                let already = f == field ? spoken : 0
                for line in done.dropFirst(already) { app.speaker.queue(line, voice: voice(f)); speaking = true }
                if !rest.isEmpty { app.speaker.queue(rest, voice: voice(f)); speaking = true }
            }
            model.results.append(SayModel.Item(result: r))
            model.draft = ""; model.pendingText = ""; model.pendingSource = ""
            app.analytics.track("say_used", r.intent.rawValue)
            if speaking { await app.speaker.waitUntilIdle(limit: .seconds(30)); speaking = false }
            if handsFree && visible && !stopRequested && micMode == .idle { await listen() }
        } catch {
            speaking = false
            if (error as? APIError) == .offline, await translateOnDevice(t) { return }
            model.busy = false
            model.error = (error as? APIError) == .offline
                ? "Couldn't reach your coach. Your sentence is kept, so retry when you're back online."
                : error.localizedDescription
            model.draft = t; typing = true
        }
    }

    /// Offline: a short translation from Apple's on-device model, marked as such on the card. False when it can't help.
    private func translateOnDevice(_ t: String) async -> Bool {
        guard OnDeviceTranslator.isEnabled, OnDeviceTranslator.isReady(for: app.lang.code) else { return false }
        model.busy = true
        defer { model.busy = false }
        guard let r = try? await OnDeviceTranslator.translate(t, language: app.lang.name, variety: app.variety.label) else { return false }
        model.results.append(SayModel.Item(result: r, offline: true))
        model.draft = ""; model.pendingText = ""; model.pendingSource = ""
        if VoiceSettings.autoSpeak && !stopRequested && !(app.skills.mode("try_first") && r.intent == .toTarget) {
            app.speaker.queue(r.close, voice: r.intent == .toTarget ? app.tts : "en-US")
        }
        return true
    }
}

struct ResultCard: View {
    @Environment(AppModel.self) private var app
    @Binding var item: SayModel.Item
    @State private var showNatural = false
    @State private var saved = false
    private var result: CoachResult { item.result }

    var body: some View {
        let target = result.intent == .toTarget ? result.close : result.source
        let veiled = result.intent == .toTarget && app.skills.mode("try_first") && !item.revealed
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                DirectionChip(intent: result.intent)
                Spacer()
                Button { app.speaker.say(target, voice: app.tts) } label: { Image(systemName: "speaker.wave.2") }
                    .accessibilityLabel("Play the \(app.lang.name)")
                Button { app.speaker.say(target, voice: app.tts, slow: true) } label: { Image(systemName: "tortoise") }
                    .accessibilityLabel("Play slowly")
                Button {
                    saved.toggle()
                    Phrasebook.shared.toggle(result)
                } label: { Image(systemName: saved ? "star.fill" : "star") }
                .accessibilityLabel(saved ? "Remove from phrasebook" : "Save to phrasebook")
                .sensoryFeedback(.selection, trigger: saved)
            }
            .foregroundStyle(LC.Color.accent)
            if veiled {
                // Try first perk: have a go before the answer shows
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(result.source).font(.lcSource).foregroundStyle(LC.Color.textSecondary)
                    HStack(spacing: Space.s) {
                        Button { Task { await tryFirst() } } label: { Label("Say it first", systemImage: "mic.fill") }.buttonStyle(.lcPrimary)
                        Button("Reveal") { reveal() }.buttonStyle(.lcSubtle)
                    }
                    if let e = item.echo { score(e) }
                }
            } else if result.alignment.isEmpty {
                // Offline answers have no word by word alignment: the sentence and its translation.
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(result.source).font(.lcSource).foregroundStyle(LC.Color.textSecondary)
                    Text(result.close).font(result.intent == .toTarget ? .lcTarget : .lcBody)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                InterlinearLine(pairs: result.alignment, bottomIsEnglish: result.intent == .toNative)
            }
            if item.offline {
                Label("Translated on this iPhone while offline. Ask your coach again later for a closer version.", systemImage: "wifi.slash")
                    .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            }
            if app.skills.mode("less_english"), let share = result.targetShare {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(share.formatted(.percent.precision(.fractionLength(0)))) in \(app.lang.name)").font(.caption)
                    XPBar(into: Int(share * 100), needed: 100, tint: .sea)
                }
            }
            if app.skills.mode("pattern_spotter"), let lessons = result.lessons, !lessons.isEmpty {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(lessons) { l in
                        NavigationLink { LessonView(ref: LessonRef(id: l.id, youSaid: result.source)) } label: {
                            Label(l.pattern, systemImage: "sparkles").font(.caption)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .foregroundStyle(Tint.sage.fg).background(Tint.sage.bg, in: Capsule())
                        }
                    }
                }
            }
            if app.skills.mode("echo") && result.intent == .toTarget && !veiled {
                HStack(spacing: Space.s) {
                    VoiceChip(symbol: "repeat", text: "Say it back") { Task { await echo() } }
                    if let e = item.echo { score(e) }
                }
            }
            if let natural = result.natural, !veiled {
                DisclosureGroup("More natural", isExpanded: $showNatural) {
                    Text(natural).font(.lcTargetBody).frame(maxWidth: .infinity, alignment: .leading).padding(.top, Space.xs)
                }
                .font(.lcCaption)
                .foregroundStyle(LC.Color.textSecondary)
            }
        }
        .lcCard()
        .onAppear { saved = Phrasebook.shared.contains(result) }
    }

    private func score(_ r: PracticeResult) -> some View {
        HStack(spacing: 6) {
            Text("\(Int(r.score * 100))%").font(.caption.weight(.semibold)).monospacedDigit()
                .padding(.horizontal, 8).padding(.vertical, 3).background(LC.Color.sunken, in: Capsule())
            Text(r.ok ? "Sounded right" : "Close").font(.caption.weight(.bold)).foregroundStyle(LC.Color.textSecondary)
        }
    }

    private func reveal() {
        item.revealed = true
        app.speaker.say(result.close, voice: app.tts)
    }

    private func heard() async -> String { (try? await app.listenOnce(target: true)) ?? "" }

    private func tryFirst() async {
        let h = await heard()
        if !h.isEmpty { item.echo = try? await app.api.practiceCompare(expected: result.close, heard: h) }
        reveal()
    }

    private func echo() async {
        let h = await heard()
        if !h.isEmpty { item.echo = try? await app.api.practiceCompare(expected: result.close, heard: h) }
    }
}

struct AnswerCard: View {
    let result: CoachResult
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                DirectionChip(intent: .ask)
                Text(result.source).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            }
            Text(result.answer ?? "").font(.lcBody)
        }
        .lcCard()
    }
}

struct PendingCard: View {
    let source: String
    var intent: CoachIntent? = nil
    var live = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let intent { DirectionChip(intent: intent) }
            Text(source.isEmpty ? " " : source).font(.lcSource).foregroundStyle(LC.Color.textSecondary)
            if live.isEmpty {
                RoundedRectangle(cornerRadius: 6).fill(LC.Color.sunken).frame(height: 24).frame(maxWidth: 240)
                    .opacity(reduceMotion ? 1 : 0.6)
                    .phaseAnimator(reduceMotion ? [1.0] : [0.5, 1.0]) { v, phase in v.opacity(phase) }
            } else {
                Text(live).font(intent == .toTarget ? .lcTarget : .lcBody).contentTransition(.opacity)
            }
        }
        .lcCard()
        .accessibilityLabel(live.isEmpty ? "Translating" : live)
    }
}
