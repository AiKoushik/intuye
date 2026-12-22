import SwiftUI

/// What the big mic is doing right now. It is the main control on Say and in rehearsals.
enum MicMode: Equatable { case idle, listening, thinking, speaking }

/// Voice first: tap to talk until you pause, hold to talk for as long as you press,
/// and tap while the coach is speaking to cut in.
struct BigMicButton: View {
    let mode: MicMode
    let level: Float
    var tint: Tint = .sea
    let onTap: () -> Void
    let onHoldBegin: () -> Void
    let onHoldEnd: () -> Void

    @State private var pressing = false
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let live = mode == .listening
        ZStack {
            if live || mode == .speaking {
                Circle().fill(tint.vivid.opacity(0.22))
                    .scaleEffect(reduceMotion ? 1.18 : 1.18 + CGFloat(live ? level : 0.15) * 0.5)
                    .animation(.easeOut(duration: 0.12), value: level)
            }
            Circle().fill(mode == .speaking ? tint.deep : live ? Tint.rose.vivid : tint.vivid)
                .offset(y: pressing ? 0 : 0)
            Circle().strokeBorder(mode == .speaking ? tint.vivid : live ? Tint.rose.deep : tint.deep, lineWidth: 4)
            Group {
                switch mode {
                case .idle: Image(systemName: "mic.fill")
                case .listening: Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                case .thinking: ProgressView().tint(LC.Color.onVivid).controlSize(.large)
                case .speaking: Image(systemName: "stop.fill")
                }
            }
            .font(.system(size: 30, weight: .bold))
            .foregroundStyle(LC.Color.onVivid)
        }
        .frame(width: 84, height: 84)
        .background(Circle().fill(mode == .listening ? Tint.rose.deep : tint.deep).offset(y: pressing ? 1 : 6))
        .offset(y: pressing ? 5 : 0)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressing else { return }
                    pressing = true
                    holdTask = Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled, pressing, mode == .idle else { return }
                        holding = true
                        onHoldBegin()
                    }
                }
                .onEnded { _ in
                    pressing = false
                    holdTask?.cancel()
                    if holding { holding = false; onHoldEnd() } else { onTap() }
                }
        )
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: pressing)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: pressing)
        .sensoryFeedback(.start, trigger: holding)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityHint(mode == .idle ? "Tap to talk until you pause, or hold while you talk" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
    }

    private var label: String {
        switch mode {
        case .idle: "Talk"
        case .listening: "Listening. Tap to send"
        case .thinking: "Working on it"
        case .speaking: "Speaking. Tap to cut in"
        }
    }
}

/// A small round voice option under the mic, like hands-free or speed.
struct VoiceChip: View {
    let symbol: String
    let text: String
    var on = false
    var tint: Tint = .sea
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(text, systemImage: symbol)
                .font(.footnote.weight(.heavy))
                .lineLimit(1)
                .padding(.horizontal, 12).frame(height: 34)
                .foregroundStyle(on ? tint.fg : LC.Color.textSecondary)
                .background(on ? tint.bg : LC.Color.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? tint.vivid : LC.Color.hairline, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
