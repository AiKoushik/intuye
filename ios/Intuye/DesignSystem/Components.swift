import IntuyeKit
import SwiftUI

// MARK: Card

struct LCCard: ViewModifier {
    var padding: CGFloat = Space.l
    var wash: Tint? = nil
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(wash?.wash ?? LC.Color.surface, in: shape)
            .overlay(shape.strokeBorder(wash.map { $0.fg.opacity(0.18) } ?? LC.Color.hairline, lineWidth: 2))
            .background(shape.fill(wash.map { $0.fg.opacity(0.22) } ?? LC.Color.hairline).offset(y: 3))  // the ledge under a card
            .padding(.bottom, 3)
    }
}

extension View {
    /// A card one layer above the page; `wash` tints it by what it holds.
    func lcCard(padding: CGFloat = Space.l, wash: Tint? = nil) -> some View { modifier(LCCard(padding: padding, wash: wash)) }

    /// Grouped lists and forms on our page colour instead of the system's black or white.
    func lcGroupedBackground(_ leading: Tint? = nil, _ trailing: Tint? = nil) -> some View {
        scrollContentBackground(.hidden)
            .background {
                if let leading, let trailing { AmbientBackground(leading, trailing) } else { LC.Color.canvas.ignoresSafeArea() }
            }
    }
}

// MARK: Buttons

/// A chunky button: a darker edge sits under it and disappears when it's pressed, so it feels like a key.
struct ChunkyButtonStyle: ButtonStyle {
    var fill: Color
    var edge: Color
    var text: Color
    var depth: CGFloat = 4
    func makeBody(configuration: Configuration) -> some View { ChunkyBody(configuration: configuration, style: self) }
}

/// A view (not the style) reads the environment, so disabled buttons dim even when one style wraps another.
private struct ChunkyBody: View {
    let configuration: ButtonStyleConfiguration
    let style: ChunkyButtonStyle
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        let down = configuration.isPressed ? style.depth : 0
        configuration.label
            .font(.headline.weight(.heavy))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(style.text)
            .background(style.fill, in: shape)
            .offset(y: down)
            .background(shape.fill(style.edge).offset(y: style.depth))
            .padding(.bottom, style.depth)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChunkyButtonStyle(fill: LC.Color.accentFill, edge: LC.Color.accentDeep, text: LC.Color.onAccent).makeBody(configuration: configuration)
    }
}

struct SubtleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChunkyButtonStyle(fill: LC.Color.accentSubtle, edge: LC.Color.accent.opacity(0.28), text: LC.Color.accent).makeBody(configuration: configuration)
    }
}

/// A button in a skill's colour (onVivid text on its vivid fill).
struct SkillButtonStyle: ButtonStyle {
    let tint: Tint
    func makeBody(configuration: Configuration) -> some View {
        ChunkyButtonStyle(fill: tint.vivid, edge: tint.deep, text: LC.Color.onVivid).makeBody(configuration: configuration)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle { static var lcPrimary: PrimaryButtonStyle { .init() } }
extension ButtonStyle where Self == SubtleButtonStyle { static var lcSubtle: SubtleButtonStyle { .init() } }
extension ButtonStyle where Self == SkillButtonStyle { static func lcSkill(_ tint: Tint) -> SkillButtonStyle { .init(tint: tint) } }

// MARK: Flow layout (wraps interlinear groups and chips)

struct FlowLayout: Layout {
    var spacing: CGFloat = 10
    var lineSpacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, sub) in subviews.enumerated() {
            let size = sub.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width && !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

// MARK: Interlinear line — the signature component

/// Your words on top (SF Pro, secondary), the other language beneath (New York serif). Tap a group to pair it;
/// new-to-you target-language words carry a saffron highlighter mark.
struct InterlinearLine: View {
    let pairs: [AlignedPair]
    /// True when the bottom line is English (target → English results), so "new" marks the top line.
    var bottomIsEnglish = false
    @State private var selected: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var app
    private var language: String { app.lang.name }

    var body: some View {
        FlowLayout(spacing: 10, lineSpacing: 12) {
            // Index identity: the same pair can appear twice in one sentence ("en ... en").
            ForEach(Array(pairs.enumerated()), id: \.offset) { index, pair in
                group(pair, index: index)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func group(_ pair: AlignedPair, index: Int) -> some View {
        let isOn = selected == index
        return VStack(alignment: .leading, spacing: 1) {
            Text(pair.src)
                .font(bottomIsEnglish ? .lcTargetBody : .lcSource)
                .foregroundStyle(isOn ? LC.Color.onHighlight : LC.Color.textSecondary)
            Text(pair.tgt)
                .font(bottomIsEnglish ? .lcSource : .lcTarget)
                .foregroundStyle(isOn ? LC.Color.onHighlight : LC.Color.textPrimary)
                .background(alignment: .bottom) {
                    if pair.new && !isOn {
                        LC.Color.highlight.frame(height: 7).offset(y: -2)
                    }
                }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
        .background(isOn ? LC.Color.highlight : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(reduceMotion ? nil : Motion.pair) { selected = isOn ? nil : index }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pair.src), \(bottomIsEnglish ? "English" : language): \(pair.tgt)\(pair.new ? ", new word" : "")")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: Small pieces

struct WordChip: View {
    let text: String
    var isNew = false
    var tint: Tint? = nil
    var body: some View {
        Text(text)
            .font(.lcTargetBody)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(tint?.bg ?? LC.Color.sunken, in: Capsule())
            .overlay(alignment: .bottom) {
                if isNew { Capsule().fill(LC.Color.highlight).frame(height: 3).padding(.horizontal, 8) }
            }
            .accessibilityLabel(isNew ? "\(text), new word" : text)
    }
}

struct DirectionChip: View {
    let intent: CoachIntent
    @Environment(AppModel.self) private var app
    var body: some View {
        let language = app.lang.name
        let tint: Tint = intent == .toNative ? .plum : intent == .toTarget ? .sea : .sand
        TintChip(tint: tint, text: intent == .toNative ? "\(language) → English" : intent == .toTarget ? "English → \(language)" : "You asked")
    }
}

struct ReadinessDots: View {
    let value: Int?
    var tint: Tint? = nil
    var body: some View {
        let c = tint?.fg ?? LC.Color.accent
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { i in
                Circle()
                    .strokeBorder(c, lineWidth: 1.5)
                    .background(Circle().fill(i <= (value ?? 0) ? c : .clear))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(value.map { "Readiness \($0) of 5" } ?? "Not rated yet")
    }
}

struct RatingButton: View {
    let rating: Rating
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.body.weight(.semibold))
                Text(label).font(.footnote.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(color)
            .background(LC.Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var label: String { ["Forgot", "Hard", "Got it", "Easy"][rating.rawValue - 1] }
    private var symbol: String { ["xmark", "tilde", "checkmark", "bolt"][rating.rawValue - 1] }
    private var color: Color { [LC.Color.danger, LC.Color.warning, LC.Color.success, LC.Color.accent][rating.rawValue - 1] }
}

struct EmptyState: View {
    let message: String
    let actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(message).font(.lcBody).foregroundStyle(LC.Color.textSecondary)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.lcSubtle)
            }
        }
        .lcCard()
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(LC.Color.danger)
            Text(message).font(.lcCaption).foregroundStyle(LC.Color.textPrimary)
            Spacer(minLength: 0)
            if let retry { Button("Retry", action: retry).font(.lcCaption.weight(.semibold)) }
        }
        .padding(Space.m)
        .background(LC.Color.sunken, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
}
