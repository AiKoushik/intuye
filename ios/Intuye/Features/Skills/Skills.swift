import IntuyeKit
import SwiftUI

// Skills, XP and perks: a quiet note when XP comes in, the card on Progress and the skill tree.
// Progress is information, not a reward (docs/research/ux). Server side: backend/app/skills. Web: web/js/skills.js.

@MainActor
@Observable
final class SkillStore {
    private(set) var state: SkillsState?
    /// The last award, shown for two seconds as a one line note.
    var note: XPAward?
    private var noteTask: Task<Void, Never>?

    func load(_ api: APIClient) async {
        if let s = try? await api.skills() { state = s }
    }

    func set(_ s: SkillsState) { state = s }

    func received(_ award: XPAward, api: APIClient) {
        guard award.gained > 0 else { return }
        note = award
        AccessibilityNotification.Announcement(xpLine(award, name: skill(award.skill)?.name ?? award.skill.capitalized)).post()
        noteTask?.cancel()
        noteTask = Task { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { note = nil } }
        Task { await load(api) }
    }

    func mode(_ id: String) -> Bool { state?.modes[id] ?? false }
    func skill(_ id: String) -> SkillInfo? { state?.skills.first { $0.id == id } }
    func perks(_ skill: String) -> [PerkInfo] { (state?.perks ?? []).filter { $0.skill == skill } }
}

/// "+10 Say", "Say level 3", or "Level 4, new perk point".
func xpLine(_ xp: XPAward, name: String) -> String {
    if xp.characterUp == true { return "Level \(xp.characterLevel ?? 0), new perk point" }
    if xp.levelUp == true { return "\(name) level \(xp.level ?? 0)" }
    return "+\(xp.gained) \(name)"
}

extension AppModel {
    /// Where an unlocked perk is used, for the perk sheet's "Try it". Sound gym perks open inside the sheet instead.
    func openPerk(_ id: String) {
        switch id {
        case "try_first", "echo", "less_english", "pattern_spotter": selectedTab = .say
        case "curveball", "no_subtitles", "role_swap": selectedTab = .scenes
        case "bigger_batch", "cloze", "strict_ear": reviewRequest += 1
        case "speed_round": speedReviewRequest += 1
        case "pop_quiz": selectedTab = .today
        case "no_choices": selectedTab = .progress
        default: break
        }
    }
}

let perkSymbol: [String: String] = [
    "try_first": "eye", "echo": "repeat", "less_english": "globe",
    "curveball": "shuffle", "no_subtitles": "eye.slash", "role_swap": "arrow.left.arrow.right",
    "bigger_batch": "square.stack.3d.up", "cloze": "text.insert", "speed_round": "timer",
    "strict_ear": "scope", "minimal_pairs": "rectangle.split.2x1", "twisters": "tornado",
    "pattern_spotter": "sparkles", "pop_quiz": "questionmark.circle", "no_choices": "pencil",
]
private let soundGymPerks: Set<String> = ["minimal_pairs", "twisters"]

// MARK: The note

struct XPNote: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let n = app.skills.note {
            HStack(spacing: Space.s) {
                Circle().fill(Tint.skill(n.skill).fg).frame(width: 8, height: 8)
                Text(xpLine(n, name: app.skills.skill(n.skill)?.name ?? n.skill.capitalized))
            }
            .font(.subheadline)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(LC.Color.hairline, lineWidth: 1))
            .transition(.opacity)
            .accessibilityHidden(true)  // announced once by SkillStore
        }
    }
}

// MARK: Progress

struct XPBar: View {
    let into: Int
    let needed: Int
    var tint: Tint? = nil
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LC.Color.sunken)
                Capsule().fill(tint?.fg ?? LC.Color.accent)
                    .frame(width: needed > 0 ? max(6, geo.size.width * CGFloat(into) / CGFloat(needed)) : geo.size.width)
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityValue(needed > 0 ? "\(into) of \(needed) XP" : "Top level")
    }
}

/// Top of Progress: overall level, the five skills and what you've done.
struct CharacterCard: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let s = app.skills.state {
            let c = s.character
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.l) {
                    ZStack {
                        Circle().stroke(LC.Color.sunken, lineWidth: 5)
                        Circle().trim(from: 0, to: c.needed > 0 ? CGFloat(c.into) / CGFloat(c.needed) : 1)
                            .stroke(LC.Color.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(c.level)").font(.title3.weight(.semibold)).monospacedDigit()
                    }
                    .frame(width: 60, height: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Level \(c.level)").font(.headline)
                        Text(c.perkPoints > 0 ? "\(c.perkPoints) perk \(c.perkPoints == 1 ? "point" : "points") to spend" : "\(c.needed - c.into) XP to level \(c.level + 1)")
                            .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                ForEach(s.skills) { k in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: Space.s) {
                            Circle().fill(Tint.skill(k.id).fg).frame(width: 8, height: 8)
                            Text(k.name).font(.subheadline)
                            Spacer()
                            Text(k.needed > 0 ? "Level \(k.level)" : "Max").font(.footnote).monospacedDigit().foregroundStyle(LC.Color.textSecondary)
                        }
                        XPBar(into: k.into, needed: k.needed, tint: Tint.skill(k.id))
                    }
                    .accessibilityElement(children: .combine)
                }
                Divider().overlay(LC.Color.hairline)
                HStack {
                    usage(s.usage.sentences, "said"); usage(s.usage.scenes, "scenes"); usage(s.usage.reviews, "reviews"); usage(s.usage.drills, "drills")
                }
                NavigationLink { SkillTreeView() } label: { Text("Skill tree") }.buttonStyle(.lcSubtle)
            }
            .lcCard()
        }
    }

    private func usage(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.headline).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(LC.Color.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: The skill tree

struct SkillTreeView: View {
    @Environment(AppModel.self) private var app
    @State private var skill = "say"
    @State private var perkSheet: PerkInfo?
    @State private var showInfo = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if let s = app.skills.state {
                    let c = s.character
                    Text(c.perkPoints > 0 ? "Level \(c.level), \(c.perkPoints) perk \(c.perkPoints == 1 ? "point" : "points") to spend" : "Level \(c.level), no perk points")
                        .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                    Picker("Skill", selection: $skill) {
                        ForEach(s.skills) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.segmented)
                    TreeDiagram(skillId: skill) { perkSheet = $0 }
                    VStack(spacing: 0) {
                        let perks = app.skills.perks(skill)
                        ForEach(Array(perks.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Divider().overlay(LC.Color.hairline).padding(.leading, Space.l) }
                            Button { perkSheet = p } label: { PerkRow(perk: p) }.buttonStyle(.plain)
                        }
                    }
                    .background(LC.Color.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(LC.Color.hairline, lineWidth: 1))
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .padding(.horizontal, Space.margin).padding(.bottom, Space.xl)
        }
        .background(LC.Color.canvas)
        .navigationTitle("Skill tree")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showInfo = true } label: { Image(systemName: "info.circle") }.accessibilityLabel("How skills work")
            }
        }
        .sheet(item: $perkSheet) { p in PerkSheet(perkId: p.id).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showInfo) { HowSkillsWork().presentationDetents([.medium]) }
        .task { await app.skills.load(app.api) }
    }
}

private func stateLabel(_ p: PerkInfo) -> String {
    switch p.state {
    case .unlocked: p.enabled ? "On" : "Off"
    case .available: "Ready"
    case .locked: "Level \(p.level)"
    }
}

struct PerkRow: View {
    let perk: PerkInfo
    var body: some View {
        HStack(spacing: Space.m) {
            Text(perk.name).font(.body).foregroundStyle(LC.Color.textPrimary)
            Spacer()
            Text(stateLabel(perk)).font(.subheadline)
                .foregroundStyle(perk.state == .unlocked && perk.enabled ? Tint.skill(perk.skill).fg : LC.Color.textSecondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(LC.Color.textTertiary)
        }
        .padding(.horizontal, Space.l).frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One skill as a small tree: its level at the bottom, the first perk above, two more branching off it.
struct TreeDiagram: View {
    @Environment(AppModel.self) private var app
    let skillId: String
    let open: (PerkInfo) -> Void

    var body: some View {
        let tint = Tint.skill(skillId)
        let perks = app.skills.perks(skillId)
        let root = perks.first { $0.requires == nil }
        let kids = root.map { r in perks.filter { $0.requires == r.id } } ?? []
        let level = app.skills.skill(skillId)?.level ?? 1
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let base = CGPoint(x: w * 0.5, y: h * 0.83)
            let mid = CGPoint(x: w * 0.5, y: h * 0.51)
            let ends = [CGPoint(x: w * 0.24, y: h * 0.19), CGPoint(x: w * 0.76, y: h * 0.19)]
            ZStack {
                Path { p in
                    if root != nil { p.move(to: base); p.addLine(to: mid) }
                    for e in ends.prefix(kids.count) { p.move(to: mid); p.addLine(to: e) }
                }
                .stroke(LC.Color.hairline, lineWidth: 1.5)
                Path { p in
                    if root?.state == .unlocked { p.move(to: base); p.addLine(to: mid) }
                    for (i, k) in kids.prefix(2).enumerated() where k.state == .unlocked { p.move(to: mid); p.addLine(to: ends[i]) }
                }
                .stroke(tint.fg, lineWidth: 1.5)
                ZStack {
                    Circle().fill(tint.fg)
                    Text("\(level)").font(.headline).foregroundStyle(LC.Color.onTint)
                }
                .frame(width: 40, height: 40)
                .position(base)
                .accessibilityLabel("\(app.skills.skill(skillId)?.name ?? ""), level \(level)")
                if let root { node(root, tint).position(mid) }
                ForEach(Array(kids.prefix(2).enumerated()), id: \.element.id) { i, k in node(k, tint).position(ends[i]) }
            }
        }
        .aspectRatio(320 / 236, contentMode: .fit)
        .lcCard(padding: Space.s)
    }

    private func node(_ p: PerkInfo, _ tint: Tint) -> some View {
        let filled = p.state == .unlocked && p.enabled
        return Button { open(p) } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle().fill(filled ? tint.fg : p.state == .unlocked ? tint.bg : LC.Color.surface)
                    Circle().strokeBorder(p.state == .locked ? LC.Color.borderStrong : tint.fg, lineWidth: p.state == .available ? 2 : 1.5)
                    Image(systemName: p.state == .locked ? "lock" : (perkSymbol[p.id] ?? "star"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(filled ? LC.Color.onTint : p.state == .locked ? LC.Color.textTertiary : tint.fg)
                }
                .frame(width: 36, height: 36)
                // The diagram keeps its shape at the largest text sizes; the perk list below it scales fully.
                Text(p.name).font(.caption).foregroundStyle(LC.Color.textSecondary).lineLimit(1).fixedSize()
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(p.name), \(stateLabel(p))")
    }
}

struct HowSkillsWork: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Text("Skills grow as you use them.")
                Text("Each new level gives a perk point.")
                Text("Perks are practice modes you can switch off.")
                Text("Nothing is ever lost.")
            }
            .lcGroupedBackground()
            .navigationTitle("Skills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: A perk

struct PerkSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let perkId: String
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            if let p = app.skills.state?.perks.first(where: { $0.id == perkId }) {
                let tint = Tint.skill(p.skill)
                let skill = app.skills.skill(p.skill)
                let points = app.skills.state?.character.perkPoints ?? 0
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        HStack(spacing: Space.m) {
                            Image(systemName: p.state == .locked ? "lock" : (perkSymbol[p.id] ?? "star"))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(p.state == .locked ? LC.Color.textTertiary : tint.fg)
                                .frame(width: 44, height: 44)
                                .background(p.state == .locked ? LC.Color.sunken : tint.bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.title2.weight(.semibold))
                                Text("\(skill?.name ?? ""), level \(p.level)").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                            }
                        }
                        Text(p.about).font(.lcBody)
                        if let error { ErrorBanner(message: error, retry: nil) }
                        switch p.state {
                        case .locked:
                            let parent = p.requires.flatMap { r in app.skills.state?.perks.first { $0.id == r } }
                            let needs = [(skill?.level ?? 1) < p.level ? "\(skill?.name ?? "") level \(p.level)" : nil,
                                         parent.flatMap { $0.state == .unlocked ? nil : $0.name }].compactMap { $0 }
                            Text("Needs \(needs.joined(separator: " and "))").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                        case .available:
                            Button(points < 1 ? "No perk points yet" : "Unlock") { Task { await unlock() } }
                                .buttonStyle(.lcPrimary).disabled(busy || points < 1)
                            Text(points < 1 ? "One comes with each new level." : "Uses 1 of \(points) \(points == 1 ? "point" : "points")")
                                .font(.lcCaption).foregroundStyle(LC.Color.textSecondary).frame(maxWidth: .infinity)
                        case .unlocked:
                            Toggle("On", isOn: Binding(get: { p.enabled }, set: { on in Task { await toggle(on) } })).lcCard()
                            if soundGymPerks.contains(p.id) {
                                NavigationLink { SoundGymView(start: p.id == "twisters" ? 1 : 0) } label: { Text("Try it") }.buttonStyle(.lcSubtle)
                            } else {
                                Button("Try it") {
                                    dismiss()
                                    Task { try? await Task.sleep(for: .milliseconds(400)); app.openPerk(p.id) }
                                }
                                .buttonStyle(.lcSubtle)
                            }
                        }
                    }
                    .padding(Space.margin)
                }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        }
    }

    private func unlock() async {
        busy = true; defer { busy = false }
        do { app.skills.set(try await app.api.unlockPerk(perkId)) } catch { self.error = error.localizedDescription }
    }

    private func toggle(_ on: Bool) async {
        do { app.skills.set(try await app.api.setPerk(perkId, enabled: on)) } catch { self.error = error.localizedDescription }
    }
}

// MARK: Sound gym (Minimal pairs and Tongue twisters perks)

struct SoundGymView: View {
    @Environment(AppModel.self) private var app
    var start = 0
    @State private var mode = -1
    @State private var pairs: [MinimalPair] = []
    @State private var twisters: [Twister] = []
    @State private var index = 0
    @State private var target: String?
    @State private var result: PracticeResult?

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                if mode >= 0 {
                    Picker("Practice", selection: $mode) {
                        Text("Minimal pairs").tag(0)
                        Text("Tongue twisters").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                if mode == 0, !pairs.isEmpty { pairCard(pairs[index % pairs.count]) }
                else if mode == 1, !twisters.isEmpty { twisterCard(twisters[index % twisters.count]) }
                else if mode >= 0 { EmptyState(message: "Unlock this in the Sounds tree.", actionTitle: nil) }
                if let r = result {
                    HStack {
                        Text(r.ok ? "Sounded right" : "Close").font(.headline)
                        Spacer()
                        Text("\(Int(r.score * 100))%").font(.subheadline.weight(.semibold)).monospacedDigit()
                            .padding(.horizontal, 10).padding(.vertical, 4).background(LC.Color.sunken, in: Capsule())
                    }
                    .lcCard()
                }
                HoldToTalkButton(isRecording: app.transcriber.isRunning, level: app.transcriber.level,
                                 onBegin: { Task { await begin() } }, onEnd: { Task { await end() } })
                Button("Next") { index += 1; result = nil; target = nil }.buttonStyle(.lcSubtle)
            }
            .padding(Space.margin)
        }
        .background(LC.Color.canvas)
        .navigationTitle("Sound gym")
        .onChange(of: mode) { index = 0; result = nil; target = nil }
        .task {
            if app.skills.mode("minimal_pairs") { pairs = (try? await app.api.pairs().pairs) ?? [] }
            if app.skills.mode("twisters") { twisters = (try? await app.api.twisters().twisters) ?? [] }
            if mode < 0 { mode = start == 1 || pairs.isEmpty ? (twisters.isEmpty ? 0 : 1) : 0 }
        }
    }

    private var expected: String {
        if mode == 0, !pairs.isEmpty { return target ?? pairs[index % pairs.count].a }
        if mode == 1, !twisters.isEmpty { return twisters[index % twisters.count].target }
        return ""
    }

    private func pairCard(_ p: MinimalPair) -> some View {
        VStack(spacing: Space.m) {
            TintChip(tint: .rose, text: p.differs)
            HStack(spacing: Space.m) {
                ForEach([p.a, p.b], id: \.self) { w in
                    Button(w) { app.speaker.say(w, voice: app.tts) }.font(.lcTargetXL).buttonStyle(.lcSubtle)
                }
            }
            Text("Say").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            Text(target ?? p.a).font(.lcTargetXL)
        }
        .lcCard()
        .onAppear { if target == nil { target = Bool.random() ? p.a : p.b } }
    }

    private func twisterCard(_ t: Twister) -> some View {
        VStack(spacing: Space.m) {
            Text(t.target).font(.lcTargetXL).multilineTextAlignment(.center)
            Text(t.en).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            HStack {
                Button { app.speaker.say(t.target, voice: app.tts) } label: { Label("Listen", systemImage: "speaker.wave.2") }.buttonStyle(.lcSubtle)
                Button { app.speaker.say(t.target, voice: app.tts, slow: true) } label: { Label("Slow", systemImage: "tortoise") }.buttonStyle(.lcSubtle)
            }
        }
        .lcCard()
    }

    private func begin() async {
        await app.holdToTalkBegan()
        try? await app.transcriber.start(locale: app.sttLocale(target: true))
    }

    private func end() async {
        let heard = await app.transcriber.stop()
        await app.holdToTalkEnded()
        guard !heard.isEmpty else { return }
        result = try? await app.api.practiceCompare(expected: expected, heard: heard)
    }
}
