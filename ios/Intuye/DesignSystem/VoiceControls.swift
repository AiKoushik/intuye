import SwiftUI

/// What the big mic is doing right now. It is the main control on Say and in rehearsals.
enum MicMode: Equatable { case idle, listening, thinking, speaking }

/// Voice first: tap to talk until you pause, hold to talk for as long as you press,
/// and tap while the coach is speaking to cut in. The state shows in the button itself, so there's no hint line
/// under it (docs/research/ux); VoiceOver reads the hint instead.
struct BigMicButton: View {
    let mode: MicMode
    let level: Float
    let onTap: () -> Void
    let onHoldBegin: () -> Void
    let onHoldEnd: () -> Void

    @State private var pressing = false
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let speaking = mode == .speaking
        ZStack {
            if mode == .listening {
                Circle().fill(LC.Color.accentSubtle)
                    .scaleEffect(reduceMotion ? 1.16 : 1.12 + CGFloat(level) * 0.3)
                    .animation(.easeOut(duration: 0.12), value: level)
            }
            Circle().fill(speaking ? LC.Color.accentSubtle : LC.Color.accentFill)
            Group {
                switch mode {
                case .idle: Image(systemName: "mic.fill")
                case .listening: Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                case .thinking: ProgressView().tint(LC.Color.onAccent)
                case .speaking: Image(systemName: "stop.fill")
                }
            }
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(speaking ? LC.Color.accent : LC.Color.onAccent)
        }
        .frame(width: 72, height: 72)
        .scaleEffect(pressing ? 0.96 : 1)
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
        .animation(.easeOut(duration: 0.12), value: pressing)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: pressing)
        .sensoryFeedback(.start, trigger: holding)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityHint(mode == .idle ? "Tap and pause when you're done, or hold while you talk" : "")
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

/// A small voice option beside the mic, like Hands-free or speed. Icon plus a short label.
struct VoiceChip: View {
    let symbol: String
    let text: String
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(text, systemImage: symbol)
                .font(.footnote)
                .lineLimit(1)
                .padding(.horizontal, 12).frame(height: 36)
                .foregroundStyle(on ? LC.Color.accent : LC.Color.textPrimary)
                .background(LC.Color.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? LC.Color.accent : LC.Color.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
