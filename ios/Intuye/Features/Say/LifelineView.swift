import SwiftUI

/// The live lifeline (R4): turn it on, keep talking to people, and whisper "how do I say ..." when a word is missing.
struct LifelineView: View {
    @Environment(AppModel.self) private var app
    var startNow = false

    var body: some View {
        let lifeline = app.lifeline
        List {
            Section {
                Text("With your earbuds in, whisper \u{201C}how do I say\u{2026}\u{201D} in a conversation. You'll hear it in \(app.lang.name), quietly.")
                    .foregroundStyle(LC.Color.textSecondary)
                Button {
                    Task { if lifeline.isOn { await lifeline.stop() } else { await lifeline.start() } }
                } label: {
                    Label(lifeline.isOn ? "Stop listening" : "Start listening", systemImage: lifeline.isOn ? "stop.fill" : "mic.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.lcPrimary)
                .listRowInsets(EdgeInsets(top: Space.s, leading: Space.l, bottom: Space.s, trailing: Space.l))
                if lifeline.isOn {
                    Label(lifeline.isAnswering ? "Finding it" : "Listening for \u{201C}how do I say\u{201D}",
                          systemImage: lifeline.isAnswering ? "ellipsis" : "ear")
                        .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                }
                if let error = lifeline.error {
                    Text(error).font(.lcCaption).foregroundStyle(LC.Color.danger)
                }
            } footer: {
                Text("Speech is turned into text on this iPhone. Each phrase you ask for is saved so you can review it later.")
            }

            if !lifeline.answers.isEmpty {
                Section("Asked") {
                    ForEach(lifeline.answers) { a in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(a.asked).font(.lcSource).foregroundStyle(LC.Color.textSecondary)
                            Text(a.said).font(.lcTarget)
                            Text("\(a.seconds.formatted(.number.precision(.fractionLength(1)))) s, \(sourceLabel(a.source))")
                                .font(.lcCaption).foregroundStyle(LC.Color.textTertiary).monospacedDigit()
                        }
                        .padding(.vertical, Space.xs)
                        .accessibilityElement(children: .combine)
                        .accessibilityAction(named: "Play again") { app.speaker.say(a.said, voice: app.tts) }
                    }
                }
            }
        }
        .lcGroupedBackground()
        .navigationTitle("Lifeline")
        .navigationBarTitleDisplayMode(.inline)
        .task { if startNow && !lifeline.isOn { await lifeline.start() } }
        .onDisappear { Task { await lifeline.stop() } }
    }

    private func sourceLabel(_ source: String) -> String {
        switch source {
        case "phrasebook": "from your phrasebook"
        case "device": "from this iPhone"
        default: "from your coach"
        }
    }
}
