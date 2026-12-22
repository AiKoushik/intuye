import IntuyeKit
import SwiftUI

@MainActor
@Observable
final class RehearseModel {
    struct Bubble: Identifiable { let id = UUID(); let coach: Bool; let text: String; let en: String?; let native: String? }
    struct Ending: Identifiable { let id = UUID(); let end: RehearsalEnd }

    var bubbles: [Bubble] = []
    var rehearsalId: String?
    var difficulty = "gentle"
    var busy = false
    var done = false
    var error: String?
    var ending: Ending?
    var hintIndex = 0

    func start(scene: ScenarioDTO, api: APIClient, speak: (String) -> Void) async {
        busy = true; defer { busy = false }
        bubbles = []; done = false; ending = nil
        do {
            let r = try await api.startRehearsal(scenarioId: scene.id, difficulty: difficulty)
            rehearsalId = r.rehearsalId
            bubbles.append(Bubble(coach: true, text: r.coach.target, en: r.coach.en, native: nil))
            speak(r.coach.target)
        } catch { self.error = error.localizedDescription }
    }

    func say(_ text: String, api: APIClient, speak: (String) -> Void) async {
        guard let id = rehearsalId, !text.isEmpty else { return }
        busy = true; defer { busy = false }
        do {
            let r = try await api.rehearsalTurn(id, text: text)
            bubbles.append(Bubble(coach: false, text: text, en: nil, native: r.native))
            bubbles.append(Bubble(coach: true, text: r.coach.target, en: r.coach.en, native: nil))
            speak(r.coach.target)
            done = r.done
        } catch { self.error = error.localizedDescription }
    }

    func end(api: APIClient) async {
        guard let id = rehearsalId else { return }
        if let e = try? await api.endRehearsal(id) { ending = Ending(end: e) }
    }
}

/// Voice role-play: the coach plays the other person in the learner's target language. Tap a coach line for
/// its English; say anything in English to get it back in the target language.
struct RehearseView: View {
    @Environment(AppModel.self) private var app
    let scene: ScenarioDTO
    @State private var model = RehearseModel()
    @State private var englishMode = false
    @State private var shown: Set<UUID> = []
    @State private var handsFree = VoiceSettings.handsFree
    @State private var speaking = false
    @State private var holding = false

    private var micMode: MicMode {
        if app.transcriber.isRunning { return .listening }
        if model.busy { return .thinking }
        if speaking { return .speaking }
        return .idle
    }

    private func start() async {
        await model.start(scene: scene, api: app.api, speak: speak)
        if model.rehearsalId != nil { app.analytics.track("rehearsal_started") }
        await afterSpeaking()
    }

    private func end() async {
        await model.end(api: app.api)
        if model.ending != nil { app.analytics.track("rehearsal_finished") }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: Space.s) {
                    let perks = ["curveball", "role_swap", "no_subtitles"].filter { app.skills.mode($0) }
                    if !perks.isEmpty {
                        FlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(perks, id: \.self) { id in
                                Label(app.skills.state?.perks.first { $0.id == id }?.name ?? id, systemImage: perkSymbol[id] ?? "star")
                                    .font(.caption.weight(.heavy)).padding(.horizontal, 10).padding(.vertical, 5)
                                    .foregroundStyle(Tint.plum.fg).background(Tint.plum.bg, in: Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(model.bubbles) { b in bubble(b).id(b.id) }
                    if model.busy { ProgressView().padding() }
                    if let e = model.error { ErrorBanner(message: e) }
                }
                .padding(.horizontal, Space.margin)
                .padding(.vertical, Space.m)
            }
            .onChange(of: model.bubbles.count) { _, _ in
                if let last = model.bubbles.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        .background(AmbientBackground(.sage, .sand))
        .navigationTitle(scene.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Difficulty", selection: $model.difficulty) {
                        Text("Gentle").tag("gentle"); Text("Real").tag("real"); Text("Fast").tag("fast")
                    }
                    Button("Restart") { Task { await start() } }
                    Button("End rehearsal") { Task { await end() } }
                } label: { Image(systemName: "slider.horizontal.3").accessibilityLabel("Rehearsal options") }
            }
        }
        .safeAreaInset(edge: .bottom) { controls }
        .onDisappear { app.speaker.stop(); app.listening = false }
        .task { if model.rehearsalId == nil { await start() } }
        .onChange(of: model.done) { _, done in if done { Task { await end() } } }
        .sheet(item: $model.ending) { ending in
            RehearsalSummary(scene: scene, end: ending.end)
        }
    }

    private func bubble(_ b: RehearseModel.Bubble) -> some View {
        HStack {
            if !b.coach { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 4) {
                if b.coach && app.skills.mode("no_subtitles") && !shown.contains(b.id) {
                    Label("Tap to read", systemImage: "waveform").font(.lcBody.weight(.semibold)).foregroundStyle(LC.Color.textSecondary)
                } else {
                    Text(b.text).font(b.coach ? .lcTarget : .lcBody)
                }
                if b.coach, shown.contains(b.id), !app.skills.mode("no_subtitles"), let en = b.en {
                    Text(en).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                }
                if let native = b.native {
                    Text("A native would say \(Text(native).font(.lcTargetBody).foregroundStyle(LC.Color.textPrimary))")
                        .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(b.coach ? Tint.topic(scene.topic, title: scene.title).bg : LC.Color.surface,
                        in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: b.coach ? 6 : 20,
                                                   bottomTrailingRadius: b.coach ? 20 : 6, topTrailingRadius: 20, style: .continuous))
            .onTapGesture { if b.coach { if shown.contains(b.id) { shown.remove(b.id) } else { shown.insert(b.id) } } }
            .contextMenu { if b.coach { Button("Play again") { app.speaker.say(b.text, voice: app.tts, slow: model.difficulty == "gentle") } } }
            .accessibilityHint(b.coach ? (app.skills.mode("no_subtitles") ? "Double-tap to read it" : "Double-tap for English") : "")
            if b.coach { Spacer(minLength: 48) }
        }
    }

    private var controls: some View {
        VStack(spacing: Space.s) {
            HStack {
                VStack(spacing: 6) {
                    VoiceChip(symbol: "lightbulb", text: "Hint", tint: .plum) { hint() }
                    VoiceChip(symbol: handsFree ? "infinity" : "hand.raised", text: "Hands-free", on: handsFree, tint: .plum) {
                        handsFree.toggle(); UserDefaults.standard.set(handsFree, forKey: "voice.handsFree")
                    }
                }
                Spacer()
                BigMicButton(mode: micMode, level: app.transcriber.level, tint: .plum,
                             onTap: { Task { await micTapped() } },
                             onHoldBegin: { Task { await talkBegan() } },
                             onHoldEnd: { Task { await talkEnded() } })
                Spacer()
                VoiceChip(symbol: "globe", text: englishMode ? "English" : app.lang.name, on: englishMode, tint: .plum) { englishMode.toggle() }
                    .accessibilityHint("Switches what language the mic listens for")
            }
            Text(micMode == .speaking ? "Tap to cut in" : micMode == .listening ? (holding ? "Let go to send" : "Listening. Pause when you're done") : "Tap to talk, or hold while you talk")
                .font(.caption.weight(.bold)).foregroundStyle(LC.Color.textSecondary)
        }
        .padding(.horizontal, Space.margin).padding(.vertical, Space.s)
        .background(LC.Color.canvas.opacity(0.96))
        .overlay(alignment: .top) { Rectangle().fill(LC.Color.hairline).frame(height: 2) }
        .disabled(model.done)
    }

    private func micTapped() async {
        switch micMode {
        case .listening: app.listening = false
        case .thinking: break
        case .speaking, .idle:
            app.speaker.stop(); speaking = false
            let heard = (try? await app.listenOnce(target: !englishMode)) ?? ""
            await send(heard)
        }
    }

    private func send(_ text: String) async {
        guard !text.isEmpty else { return }
        await model.say(text, api: app.api, speak: speak)
        await afterSpeaking()
    }

    /// Hands-free: once the partner has finished talking, listen for the reply.
    private func afterSpeaking() async {
        guard speaking else { return }
        await app.speaker.waitUntilIdle(limit: .seconds(30))
        speaking = false
        if handsFree && !model.done && micMode == .idle { await micTapped() }
    }

    private func hint() {
        guard let keys = scene.phrases?.key, !keys.isEmpty else { return }
        let p = keys[model.hintIndex % keys.count]
        model.hintIndex += 1
        model.bubbles.append(.init(coach: false, text: "Try: \(p.target)", en: nil, native: nil))
    }

    private func speak(_ text: String) {
        guard VoiceSettings.autoSpeak || app.skills.mode("no_subtitles") else { return }
        app.speaker.say(text, voice: app.tts, slow: model.difficulty == "gentle")
        speaking = true
    }

    private func talkBegan() async {
        holding = true
        app.speaker.stop(); speaking = false
        await app.holdToTalkBegan()
        let locale = app.sttLocale(target: !englishMode)
        do { try await app.transcriber.start(locale: locale) } catch {
            model.error = error.localizedDescription; await app.holdToTalkEnded()
        }
    }

    private func talkEnded() async {
        holding = false
        let text = await app.transcriber.stop()
        await app.holdToTalkEnded()
        await send(text)
    }
}

struct RehearsalSummary: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let scene: ScenarioDTO
    let end: RehearsalEnd
    @State private var rated: Int?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.l) {
                Text(end.summary).font(.lcBody)
                Text("Keep these").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                ForEach(end.keepPhrases, id: \.self) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.target).font(.lcTarget)
                        Text(p.en).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                    }
                }
                Text("How ready do you feel now?").font(.lcBody).padding(.top, Space.m)
                HStack {
                    ForEach(1...5, id: \.self) { v in
                        Button("\(v)") {
                            rated = v
                            Task { _ = try? await app.api.rate(scene.id, value: v, phase: "after"); app.refreshToken += 1 }
                        }
                        .buttonStyle(.bordered)
                        .tint(rated == v ? LC.Color.accent : LC.Color.borderStrong)
                    }
                }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.lcPrimary)
            }
            .padding(Space.margin)
            .navigationTitle("Rehearsal done")
        }
        .presentationDetents([.large])
    }
}
