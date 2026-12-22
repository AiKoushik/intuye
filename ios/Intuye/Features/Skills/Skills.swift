import IntuyeKit
import SwiftUI

// Skills, XP and perks: the character sheet, celebrations and the constellation skill tree.
// Server side: backend/app/skills. Web version: web/js/skills.js.

@MainActor
@Observable
final class SkillStore {
    private(set) var state: SkillsState?
    var toast: XPAward?
    var levelUp: XPAward?
    var showTree = false
    var treeSkill = "say"
    private var toastTask: Task<Void, Never>?

    func load(_ api: APIClient) async {
        if let s = try? await api.skills() { state = s }
    }

    func set(_ s: SkillsState) { state = s }

    /// An award arrived with a response: show the toast, refresh, and celebrate a level.
    func received(_ award: XPAward, api: APIClient) {
        toast = award
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { toast = nil } }
        Task {
            await load(api)
            if award.levelUp == true || award.characterUp == true { levelUp = award }
        }
    }

    func mode(_ id: String) -> Bool { state?.modes[id] ?? false }
    func skill(_ id: String) -> SkillInfo? { state?.skills.first { $0.id == id } }
    func perks(_ skill: String) -> [PerkInfo] { (state?.perks ?? []).filter { $0.skill == skill } }
    func openTree(_ skill: String? = nil) { if let skill { treeSkill = skill }; showTree = true }
}

let perkSymbol: [String: String] = [
    "try_first": "eye", "echo": "repeat", "less_english": "globe",
    "curveball": "shuffle", "no_subtitles": "eye.slash", "role_swap": "arrow.left.arrow.right",
    "bigger_batch": "square.stack.3d.up", "cloze": "text.insert", "speed_round": "timer",
    "strict_ear": "scope", "minimal_pairs": "rectangle.split.2x1", "twisters": "tornado",
    "pattern_spotter": "sparkles", "pop_quiz": "questionmark.circle", "no_choices": "pencil",
]
let skillSymbol: [String: String] = ["say": "text.bubble", "scenes": "theatermasks", "words": "rectangle.stack", "sounds": "ear", "grammar": "book"]

// MARK: Celebrations

struct XPToast: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let t = app.skills.toast, t.gained > 0 {
            let tint = Tint.skill(t.skill)
            Label("+\(t.gained) \(app.skills.skill(t.skill)?.name ?? t.skill.capitalized) XP", systemImage: "star.fill")
                .font(.subheadline.weight(.black))
                .foregroundStyle(LC.Color.onVivid)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(tint.vivid, in: Capsule())
                .background(Capsule().fill(tint.deep).offset(y: 4))
                .shadow(color: .black.opacity(0.15), radius: 10, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

struct LevelUpView: View {
    @Environment(AppModel.self) private var app
    let award: XPAward
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = Tint.skill(award.skill)
        let char = award.characterUp == true
        let skill = app.skills.skill(award.skill)
        let points = app.skills.state?.character.perkPoints ?? 0
        let number: Int = char ? (award.characterLevel ?? 0) : (award.level ?? 0)
        let name: String = skill?.name ?? "Your skill"
        let title: String = char ? "Level \(number)!" : "\(name) level \(number)"
        let spend: String = points > 1 ? " (\(points) to spend)" : ""
        let line: String = char ? "You earned a perk point\(spend). Spend it on a new way to practise." : "\(name) keeps growing."
        let canSpend: Bool = char || app.skills.perks(award.skill).contains { $0.state == .available }
        ZStack {
            RadialGradient(colors: [tint.wash, LC.Color.canvas], center: .init(x: 0.5, y: 0.38), startRadius: 10, endRadius: 420).ignoresSafeArea()
            if !reduceMotion { Confetti().ignoresSafeArea().allowsHitTesting(false) }
            VStack(spacing: Space.l) {
                Spacer()
                Text("\(number)")
                    .font(.system(size: 60, weight: .black, design: .rounded))
                    .foregroundStyle(LC.Color.onVivid)
                    .frame(width: 136, height: 136)
                    .background(tint.vivid, in: Circle())
                    .background(Circle().fill(tint.deep).offset(y: 8))
                    .overlay(Circle().strokeBorder(tint.vivid.opacity(0.5), style: StrokeStyle(lineWidth: 4, dash: [6, 8])).padding(-12))
                    .scaleEffect(shown || reduceMotion ? 1 : 0.3)
                    .rotationEffect(.degrees(shown || reduceMotion ? 0 : -30))
                Text(title)
                    .font(.largeTitle.weight(.black)).multilineTextAlignment(.center)
                Text(line)
                    .font(.body).foregroundStyle(LC.Color.textSecondary).multilineTextAlignment(.center).frame(maxWidth: 300)
                Spacer()
                if canSpend {
                    Button("Open the skill tree") { app.skills.levelUp = nil; app.skills.openTree(award.skill) }.buttonStyle(.lcSkill(tint))
                }
                Button("Keep going") { app.skills.levelUp = nil }.buttonStyle(.lcSubtle)
            }
            .padding(Space.margin)
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.55)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
        .accessibilityAddTraits(.isModal)
    }
}

private struct Confetti: View {
    @State private var fall = false
    private let colors: [Color] = Tint.allCases.map(\.vivid)
    var body: some View {
        GeometryReader { geo in
            ForEach(0..<36, id: \.self) { i in piece(i, in: geo.size) }
        }
        .onAppear { fall = true }
    }

    private func piece(_ i: Int, in size: CGSize) -> some View {
        let angle: Double = fall ? Double(i * 47 + 360) : Double(i * 23)
        let x: CGFloat = CGFloat((i * 37) % 100) / 100 * size.width
        let y: CGFloat = fall ? size.height + 40 : -20
        let duration: Double = 2.2 + Double(i % 7) * 0.12
        let delay: Double = Double(i % 9) * 0.06
        return RoundedRectangle(cornerRadius: 3)
            .fill(colors[i % colors.count])
            .frame(width: 9, height: 13)
            .rotationEffect(.degrees(angle))
            .position(x: x, y: y)
            .animation(.easeIn(duration: duration).delay(delay), value: fall)
    }
}

// MARK: Badges and the character sheet

struct XPBadge: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let c = app.skills.state?.character {
            Button { app.skills.openTree() } label: {
                HStack(spacing: 6) {
                    Text("\(c.level)").font(.caption.weight(.black)).foregroundStyle(LC.Color.onVivid)
                        .frame(width: 24, height: 24).background(LC.Color.xp, in: Circle())
                    Text("\(c.xp) XP").font(.subheadline.weight(.black))
                    if c.perkPoints > 0 { Text("+\(c.perkPoints)").font(.subheadline.weight(.black)).foregroundStyle(LC.Color.xp) }
                }
                .padding(.leading, 6).padding(.trailing, 12).frame(height: 34)
                .background(LC.Color.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(LC.Color.hairline, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Level \(c.level)\(c.perkPoints > 0 ? ", \(c.perkPoints) perk points to spend" : ""). Open the skill tree")
        }
    }
}

struct XPBar: View {
    let into: Int
    let needed: Int
    var tint: Tint? = nil
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LC.Color.sunken)
                Capsule().fill(tint?.vivid ?? LC.Color.xp)
                    .frame(width: needed > 0 ? max(8, geo.size.width * CGFloat(into) / CGFloat(needed)) : geo.size.width)
            }
        }
        .frame(height: 12)
        .accessibilityElement()
        .accessibilityValue(needed > 0 ? "\(into) of \(needed) XP" : "Top level")
    }
}

struct CharacterCard: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let s = app.skills.state {
            let c = s.character
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.l) {
                    ZStack {
                        Circle().stroke(LC.Color.sunken, lineWidth: 8)
                        Circle().trim(from: 0, to: c.needed > 0 ? CGFloat(c.into) / CGFloat(c.needed) : 1)
                            .stroke(LC.Color.xp, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(c.level)").font(.title.weight(.black))
                    }
                    .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Level \(c.level)").font(.title3.weight(.heavy))
                        Text("\(c.needed - c.into) XP to level \(c.level + 1) · \(c.xpThisWeek) XP this week").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                        if c.perkPoints > 0 {
                            Label("\(c.perkPoints) perk \(c.perkPoints == 1 ? "point" : "points") to spend", systemImage: "star.fill")
                                .font(.caption.weight(.heavy)).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(LC.Color.xp.opacity(0.18), in: Capsule())
                        }
                    }
                }
                ForEach(s.skills) { k in
                    let tint = Tint.skill(k.id)
                    HStack(spacing: Space.m) {
                        Text("\(k.level)").font(.subheadline.weight(.black)).foregroundStyle(LC.Color.onVivid)
                            .frame(width: 34, height: 34).background(tint.vivid, in: RoundedRectangle(cornerRadius: 11))
                            .background(RoundedRectangle(cornerRadius: 11).fill(tint.deep).offset(y: 3))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(k.name).font(.subheadline.weight(.heavy)); Spacer()
                                Text(k.needed > 0 ? "\(k.into) / \(k.needed)" : "Max").font(.caption.monospacedDigit()).foregroundStyle(LC.Color.textSecondary) }
                            XPBar(into: k.into, needed: k.needed, tint: tint)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: Space.s) {
                    usage(s.usage.sentences, "said"); usage(s.usage.scenes, "scenes"); usage(s.usage.reviews, "reviews"); usage(s.usage.drills, "drills")
                }
                Button { app.skills.openTree() } label: { Label("Open the skill tree", systemImage: "point.3.connected.trianglepath.dotted") }
                    .buttonStyle(.lcPrimary)
            }
            .lcCard()
        }
    }

    private func usage(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) { Text("\(n)").font(.title3.weight(.black)).monospacedDigit(); Text(label).font(.caption2.weight(.bold)).foregroundStyle(LC.Color.textSecondary) }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(LC.Color.sunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: The skill tree

struct SkillTreeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var perkSheet: PerkInfo?

    var body: some View {
        @Bindable var skills = app.skills
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if let s = skills.state {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Level \(s.character.level)").font(.headline)
                            Text(s.character.perkPoints > 0 ? "\(s.character.perkPoints) perk \(s.character.perkPoints == 1 ? "point" : "points") to spend" : "No perk points right now")
                                .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                        }
                        Spacer()
                        XPBadge()
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s) {
                            ForEach(s.skills) { k in
                                let tint = Tint.skill(k.id), on = k.id == skills.treeSkill
                                Button { skills.treeSkill = k.id } label: {
                                    HStack(spacing: 6) {
                                        Text("\(k.level)").font(.caption2.weight(.black)).foregroundStyle(LC.Color.onVivid).frame(width: 22, height: 22).background(tint.vivid, in: Circle())
                                        Text(k.name).font(.subheadline.weight(.heavy))
                                    }
                                    .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 7)
                                    .background(on ? tint.wash : LC.Color.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(on ? tint.vivid : LC.Color.hairline, lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    Constellation(skillId: skills.treeSkill) { perkSheet = $0 }
                    ForEach(skills.perks(skills.treeSkill)) { p in
                        Button { perkSheet = p } label: { PerkRow(perk: p) }.buttonStyle(.plain)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .padding(.horizontal, Space.margin).padding(.bottom, Space.xl)
        }
        .background(LC.Color.canvas)
        .navigationTitle("Skill tree")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .sheet(item: $perkSheet) { p in PerkSheet(perkId: p.id).presentationDetents([.medium, .large]) }
        .task { await app.skills.load(app.api) }
    }
}

struct PerkRow: View {
    let perk: PerkInfo
    var body: some View {
        let tint = Tint.skill(perk.skill), locked = perk.state == .locked
        HStack(spacing: Space.m) {
            Image(systemName: locked ? "lock" : (perkSymbol[perk.id] ?? "star"))
                .frame(width: 36, height: 36)
                .foregroundStyle(locked ? LC.Color.textTertiary : tint.fg)
                .background(locked ? LC.Color.sunken : tint.bg, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(perk.name).font(.headline)
                Text(perk.about).font(.lcCaption).foregroundStyle(LC.Color.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.s)
            Text(perk.state == .unlocked ? (perk.enabled ? "On" : "Off") : perk.state == .available ? "Ready" : "Level \(perk.level)")
                .font(.caption.weight(.heavy)).padding(.horizontal, 10).padding(.vertical, 4)
                .foregroundStyle(tint.fg).background(tint.bg, in: Capsule())
        }
        .lcCard()
        .accessibilityElement(children: .combine)
    }
}

/// One skill drawn as a constellation: its star at the bottom, the first perk above, two more branching off it.
struct Constellation: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    let skillId: String
    let open: (PerkInfo) -> Void

    var body: some View {
        let tint = Tint.skill(skillId)
        let perks = app.skills.perks(skillId)
        let root = perks.first { $0.requires == nil }
        let kids = perks.filter { $0.requires == root?.id && root != nil }
        let skill = app.skills.skill(skillId)
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let base = CGPoint(x: w * 0.5, y: h * 0.84)
            let mid = CGPoint(x: w * 0.5, y: h * 0.55)
            let ends = [CGPoint(x: w * 0.24, y: h * 0.29), CGPoint(x: w * 0.76, y: h * 0.29)]
            ZStack {
                Canvas { ctx, size in
                    var rng = SeededRandom(seed: UInt64(skillId.unicodeScalars.reduce(7) { $0 &* 31 &+ UInt64($1.value) }))
                    for _ in 0..<46 {
                        let p = CGPoint(x: rng.next() * size.width, y: rng.next() * size.height * 0.8)
                        let r = 0.6 + rng.next() * 1.3
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                                 with: .color(scheme == .dark ? .white.opacity(0.7) : LC.Color.textTertiary.opacity(0.35)))
                    }
                    var links: [(CGPoint, CGPoint, Bool)] = []
                    if let root { links.append((base, mid, root.state == .unlocked)) }
                    for (i, k) in kids.prefix(2).enumerated() { links.append((mid, ends[i], k.state == .unlocked)) }
                    for (a, b, lit) in links {
                        var path = Path(); path.move(to: a); path.addLine(to: b)
                        ctx.stroke(path, with: .color(lit ? tint.vivid : LC.Color.borderStrong.opacity(0.6)),
                                   style: StrokeStyle(lineWidth: lit ? 3 : 2, lineCap: .round, dash: lit ? [] : [3, 6]))
                    }
                }
                StarNode(text: "\(skill?.level ?? 1)", symbol: nil, tint: tint, state: nil, enabled: true, size: 68)
                    .position(base)
                    .accessibilityLabel("\(skill?.name ?? "") level \(skill?.level ?? 1)")
                if let root {
                    node(root, tint).position(mid)
                }
                ForEach(Array(kids.prefix(2).enumerated()), id: \.element.id) { i, k in
                    node(k, tint).position(ends[i])
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(skill?.name ?? "").font(.title3.weight(.black))
                        Spacer()
                        Text("Lv \(skill?.level ?? 1)").font(.title3.weight(.black))
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text(skill?.about ?? "").font(.caption.weight(.bold))
                        Spacer()
                        Text((skill?.needed ?? 0) > 0 ? "\(skill?.into ?? 0) / \(skill?.needed ?? 0) XP" : "Max level").font(.caption.weight(.bold)).monospacedDigit()
                    }
                    .foregroundStyle(scheme == .dark ? Color(white: 0.78) : LC.Color.textSecondary)
                    Spacer()
                }
                .foregroundStyle(scheme == .dark ? .white : LC.Color.textPrimary)
                .padding(Space.l)
            }
        }
        .aspectRatio(1 / 1.05, contentMode: .fit)
        .background(sky(tint))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(scheme == .dark ? Color(red: 0.15, green: 0.19, blue: 0.31) : LC.Color.hairline, lineWidth: 2))
    }

    @ViewBuilder private func sky(_ tint: Tint) -> some View {
        if scheme == .dark {
            ZStack {
                LinearGradient(colors: [Color(red: 0.04, green: 0.06, blue: 0.13), Color(red: 0.09, green: 0.13, blue: 0.24)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [tint.vivid.opacity(0.28), .clear], center: .bottom, startRadius: 10, endRadius: 260)
            }
        } else {
            ZStack {
                LinearGradient(colors: [LC.Color.surfaceRaised, LC.Color.canvas], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [tint.wash, .clear], center: .bottom, startRadius: 10, endRadius: 280)
            }
        }
    }

    private func node(_ p: PerkInfo, _ tint: Tint) -> some View {
        Button { open(p) } label: {
            VStack(spacing: 4) {
                StarNode(text: nil, symbol: p.state == .locked ? "lock" : (perkSymbol[p.id] ?? "star"), tint: tint, state: p.state, enabled: p.enabled, size: 52)
                Text(p.name).font(.caption.weight(.heavy)).foregroundStyle(scheme == .dark ? .white : LC.Color.textPrimary)
                if p.state == .locked { Text("Level \(p.level)").font(.caption2.weight(.bold)).foregroundStyle(scheme == .dark ? Color(white: 0.7) : LC.Color.textSecondary) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(p.name), \(p.state == .unlocked ? (p.enabled ? "on" : "off") : p.state == .available ? "ready to unlock" : "needs level \(p.level)")")
    }
}

struct StarNode: View {
    let text: String?
    let symbol: String?
    let tint: Tint
    let state: PerkState?   // nil for the skill's own star
    let enabled: Bool
    let size: CGFloat
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lit = state == nil || state == .unlocked
        ZStack {
            if state == .available && !reduceMotion {
                Circle().stroke(tint.vivid, lineWidth: 2).scaleEffect(pulse ? 1.6 : 1).opacity(pulse ? 0 : 0.7)
                    .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false), value: pulse)
            }
            Circle().fill(lit ? (enabled ? tint.vivid : tint.vivid.opacity(0.45)) : LC.Color.surface)
            Circle().strokeBorder(lit ? tint.deep : (state == .available ? tint.vivid : LC.Color.borderStrong), lineWidth: state == .available ? 3.5 : 3)
            if let text { Text(text).font(.system(size: size * 0.36, weight: .black, design: .rounded)).foregroundStyle(LC.Color.onVivid) }
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(lit ? LC.Color.onVivid : state == .available ? tint.fg : LC.Color.textTertiary)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: lit && enabled ? tint.vivid.opacity(0.6) : .clear, radius: 10)
        .onAppear { pulse = true }
    }
}

struct SeededRandom {
    private var x: UInt64
    init(seed: UInt64) { x = seed == 0 ? 1 : seed }
    mutating func next() -> CGFloat { x = x &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((x >> 33) % 10_000) / 10_000 }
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
                                .font(.title2.weight(.bold)).foregroundStyle(p.state == .locked ? LC.Color.textTertiary : LC.Color.onVivid)
                                .frame(width: 56, height: 56)
                                .background(p.state == .locked ? LC.Color.sunken : tint.vivid, in: RoundedRectangle(cornerRadius: 18))
                            VStack(alignment: .leading) {
                                Text(p.name).font(.title.weight(.black))
                                Text("\(skill?.name ?? "") perk · level \(p.level)").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                            }
                        }
                        Text(p.about).font(.lcBody)
                        if let error { ErrorBanner(message: error, retry: nil) }
                        switch p.state {
                        case .locked:
                            let parent = p.requires.flatMap { r in app.skills.state?.perks.first { $0.id == r } }
                            let needs = [(skill?.level ?? 1) < p.level ? "\(skill?.name ?? "") level \(p.level) (you're on \(skill?.level ?? 1))" : nil,
                                         parent.flatMap { $0.state == .unlocked ? nil : $0.name }].compactMap { $0 }
                            VStack(alignment: .leading, spacing: 4) { Text("Needs").font(.headline); Text(needs.joined(separator: " and ")).foregroundStyle(LC.Color.textSecondary) }.lcCard()
                        case .available:
                            Button(points < 1 ? "No perk points yet" : "Unlock for 1 point (\(points) left)") { Task { await unlock() } }
                                .buttonStyle(.lcSkill(tint)).disabled(busy || points < 1)
                            if points < 1 { Text("You get a perk point every time your overall level goes up.").font(.lcCaption).foregroundStyle(LC.Color.textSecondary) }
                        case .unlocked:
                            Toggle(p.enabled ? "On" : "Off", isOn: Binding(get: { p.enabled }, set: { on in Task { await toggle(on) } })).lcCard()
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
    @State private var mode = 0
    @State private var pairs: [MinimalPair] = []
    @State private var twisters: [Twister] = []
    @State private var index = 0
    @State private var target: String?
    @State private var result: PracticeResult?

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                Picker("Practice", selection: $mode) {
                    Text("Minimal pairs").tag(0).disabled(pairs.isEmpty)
                    Text("Tongue twisters").tag(1).disabled(twisters.isEmpty)
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { index = 0; result = nil; target = nil }
                if mode == 0, !pairs.isEmpty { pairCard(pairs[index % pairs.count]) }
                else if mode == 1, !twisters.isEmpty { twisterCard(twisters[index % twisters.count]) }
                else { EmptyState(message: "Unlock Minimal pairs or Tongue twisters in the Sounds tree.", actionTitle: nil) }
                if let r = result {
                    HStack {
                        Text(r.ok ? "Sounded right" : "Close. Try again").font(.headline)
                        Spacer()
                        Text("\(Int(r.score * 100))%").font(.headline.weight(.black)).foregroundStyle(LC.Color.onVivid)
                            .padding(.horizontal, 12).padding(.vertical, 4).background(Tint.rose.vivid, in: Capsule())
                    }
                    .lcCard()
                }
                HoldToTalkButton(isRecording: app.transcriber.isRunning, level: app.transcriber.level,
                                 onBegin: { Task { await begin() } }, onEnd: { Task { await end() } })
                Button("Next") { index += 1; result = nil; target = nil }.buttonStyle(.lcSubtle)
            }
            .padding(Space.margin)
        }
        .background(AmbientBackground(.rose, .sand))
        .navigationTitle("Sound gym")
        .task {
            if app.skills.mode("minimal_pairs") { pairs = (try? await app.api.pairs().pairs) ?? [] }
            if app.skills.mode("twisters") { twisters = (try? await app.api.twisters().twisters) ?? [] }
            if pairs.isEmpty { mode = 1 }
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
            Text("Tap to hear each. Then say:").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            Text(target ?? p.a).font(.lcTargetXL)
        }
        .lcCard(wash: .rose)
        .onAppear { if target == nil { target = Bool.random() ? p.a : p.b } }
    }

    private func twisterCard(_ t: Twister) -> some View {
        VStack(spacing: Space.m) {
            Text(t.target).font(.lcTargetXL).multilineTextAlignment(.center)
            Text(t.en).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            HStack {
                Button("Listen") { app.speaker.say(t.target, voice: app.tts) }.buttonStyle(.lcSubtle)
                Button("Slowly") { app.speaker.say(t.target, voice: app.tts, slow: true) }.buttonStyle(.lcSubtle)
            }
        }
        .lcCard(wash: .rose)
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
