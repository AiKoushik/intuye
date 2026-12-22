import IntuyeKit
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @State private var today: TodayDTO?
    @State private var error: String?
    @State private var showReview = false
    @State private var showSpeed = false
    @State private var showSettings = false
    @State private var reflection: Reflection?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                    Spacer()
                    XPBadge()
                }
                Text(greeting).font(.lcDisplay).padding(.bottom, Space.s)

                if let error { ErrorBanner(message: error) { Task { await load() } } }

                if let scene = today?.nextScenario {
                    NavigationLink { SceneDetailView(scenarioId: scene.id) } label: { comingUp(scene) }.buttonStyle(.plain)
                } else if today != nil {
                    EmptyState(message: "Nothing coming up yet. Tell your coach about a situation you'd like to be ready for.",
                               actionTitle: "Add a scene") { app.selectedTab = .scenes }
                }
                if let n = today?.suggestedScenarios, n > 0 {
                    Button { app.selectedTab = .scenes } label: {
                        Label(n == 1 ? "1 scene suggested from what you talk about" : "\(n) scenes suggested from what you talk about",
                              systemImage: "sparkles").font(.lcCaption)
                    }
                }
                if let reflection { ReflectionCard(reflection: reflection) }
                if let quiz = today?.quiz { PopQuizCard(quiz: quiz) }
                words
                if let recent = today?.recent, !recent.isEmpty {
                    HStack {
                        Text("Recent sentences").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                        Spacer()
                        NavigationLink("See all") { MomentsView() }.font(.lcCaption.weight(.semibold))
                    }
                    .padding(.top, Space.l)
                    ForEach(recent) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.text).font(.lcSource).foregroundStyle(LC.Color.textSecondary)
                            if let t = r.closeTarget { Text(t).font(.lcTarget) }
                        }
                        .lcCard()
                    }
                } else if today != nil {
                    EmptyState(message: "Say anything in English to get started.", actionTitle: "Open Say") { app.selectedTab = .say }
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, Space.xxl)
        }
        .background(AmbientBackground(.sand, .rose))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "person.crop.circle") }.accessibilityLabel("Settings")
            }
        }
        .refreshable { await load() }
        .task(id: app.refreshToken) { await load() }
        .fullScreenCover(isPresented: $showReview, onDismiss: { Task { await load() } }) { ReviewSessionView() }
        .fullScreenCover(isPresented: $showSpeed, onDismiss: { Task { await load() } }) { ReviewSessionView(speed: true) }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        let part = h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
        return app.firstName.map { "\(part), \($0)" } ?? part
    }

    private func comingUp(_ s: ScenarioDTO) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            let tint = Tint.topic(s.topic, title: s.title)
            HStack(alignment: .top, spacing: Space.m) {
                TintTile(tint: tint, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.lcHeadline).foregroundStyle(LC.Color.textPrimary)
                    Text(whenLabel(s)).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                }
                Spacer()
                ReadinessDots(value: s.readiness.current, tint: tint)
            }
            Text((s.readiness.after ?? 0) > 0 ? "Rehearse again" : "Prep").buttonLike()
        }
        .lcCard(wash: Tint.topic(s.topic, title: s.title))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            let count = today?.wordsReady.count ?? 0
            HStack(spacing: Space.m) {
                TintTile(tint: .sand, symbol: "rectangle.stack", size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(count > 0 ? "\(count) words ready" : "Your words").font(.lcHeadline)
                    Text(count > 0 ? "From what you said and what's coming up" : "Get 5–10 words picked from your week")
                        .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                }
            }
            if let items = today?.wordsReady.previewItems, !items.isEmpty {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(items, id: \.target) { WordChip(text: $0.target, tint: Tint.reason($0.origin)) }
                }
            }
            HStack(spacing: Space.s) {
                Button(count > 0 ? "Start review" : "Get today's words") { showReview = true }.buttonStyle(.lcSkill(.sand))
                if app.skills.mode("speed_round") && count > 0 {
                    Button { showSpeed = true } label: { Label("Speed round", systemImage: "timer") }.buttonStyle(.lcSubtle)
                }
            }
        }
        .lcCard(wash: .sand)
    }

    private func load() async {
        do {
            today = try await app.api.today(); error = nil
            // The weekly reflection shows on Mondays, in the learner's own calendar.
            reflection = Calendar.current.component(.weekday, from: .now) == 2 ? (try? await app.api.progress())?.reflection : nil
        } catch { self.error = error.localizedDescription }
    }
}

func whenLabel(_ s: ScenarioDTO) -> String {
    guard let date = LCDate.parse(s.startsAt) else { return s.kind == "recurring" ? "Comes up often" : "Whenever you're ready" }
    let raw = date.formatted(.relative(presentation: .named))
    let rel = raw.prefix(1).uppercased() + raw.dropFirst()
    let time = date.formatted(date: .omitted, time: .shortened)
    return s.kind == "upcoming" ? "\(rel) at \(time), from your calendar" : "\(rel) at \(time)"
}

private extension Text {
    /// Looks like the primary button inside a tappable card (the card itself is the button).
    func buttonLike() -> some View {
        self.font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(LC.Color.onAccent)
            .background(LC.Color.accentFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
}


/// Pop quiz perk: one check a day from a lesson you've opened.
struct PopQuizCard: View {
    @Environment(AppModel.self) private var app
    let quiz: PopQuiz
    @State private var picked: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                Image(systemName: "questionmark.circle").foregroundStyle(Tint.sage.fg).frame(width: 32, height: 32)
                    .background(Tint.sage.bg, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading) { Text("Pop quiz").font(.headline); Text(quiz.pattern).font(.lcTargetBody).foregroundStyle(LC.Color.textSecondary) }
            }
            Text("Which is right?").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            Text(quiz.check.prompt).font(.lcHeadline)
            ForEach(Array(quiz.check.options.enumerated()), id: \.offset) { i, o in
                Button {
                    guard picked == nil else { return }
                    picked = i
                    if i == quiz.check.answer { app.speaker.say(o, voice: app.tts) }
                    Task { try? await app.api.lessonCheck(quiz.lessonId, correct: i == quiz.check.answer) }
                } label: {
                    HStack { Text(o).font(.lcTarget); Spacer(); if picked != nil && i == quiz.check.answer { Image(systemName: "checkmark") } }
                        .padding(.horizontal, Space.l).padding(.vertical, 11)
                        .background(picked == nil ? LC.Color.surface : i == quiz.check.answer ? Tint.sage.wash : i == picked ? Tint.rose.wash : LC.Color.surface,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(LC.Color.hairline, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .disabled(picked != nil)
            }
        }
        .lcCard(wash: .sage)
    }
}
