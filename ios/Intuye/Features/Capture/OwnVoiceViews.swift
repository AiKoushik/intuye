import IntuyeKit
import SwiftUI

/// "Your voice" in Capture settings: set up, turn on or off, how strict, what was skipped, delete.
struct OwnVoiceSection: View {
    @Environment(AppModel.self) private var model
    @State private var settingUp = false
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var voice = model.ownVoice
        Section {
            if voice.profile == nil {
                Button("Teach Intuye your voice") { settingUp = true }
            } else {
                Toggle("Only keep my voice", isOn: $voice.isOn)
                if voice.isOn {
                    Picker("How strict", selection: $voice.strictness) {
                        ForEach(VoiceStrictness.allCases) { Text($0.label).tag($0) }
                    }
                }
                NavigationLink {
                    SkippedSentencesView()
                } label: {
                    LabeledContent("Skipped today", value: "\(voice.skipped.count)")
                }
                Button("Teach it again") { settingUp = true }
                Button("Delete my voice", role: .destructive) { confirmDelete = true }
            }
        } header: {
            Text("Your voice")
        } footer: {
            Text(voice.profile == nil
                 ? "Takes about 30 seconds. Then capture keeps your sentences and skips the TV and people nearby. Your voice stays on this iPhone."
                 : "Skipped sentences stay on this iPhone until midnight, so you can keep any that were yours.")
        }
        .onChange(of: voice.isOn) { Task { await model.capture.restart() } }
        .sheet(isPresented: $settingUp) { VoiceSetupView() }
        .confirmationDialog("Delete your voice from this iPhone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.ownVoice.delete()
                Task { await model.capture.restart() }
            }
        } message: {
            Text("Capture will keep every voice it hears until you teach it again.")
        }
    }
}

/// Reading aloud for about 30 seconds, to learn the learner's voice.
struct VoiceSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable { case ready, listening, saving, done }
    @State private var step: Step = .ready
    @State private var sink = VoiceFrameSink(keepAll: true)
    @State private var seconds: Double = 0
    @State private var note: String?
    @State private var watcher: Task<Void, Never>?

    /// Speech seconds to collect: comfortably more than the profile needs.
    private static let target: Double = 20

    static let lines = [
        "I usually wake up early and make a cup of coffee before work.",
        "On weekends I like to walk by the river with my family.",
        "Could you tell me how to get to the nearest train station?",
        "Last month we watched a film about a journey across the mountains.",
        "Please remind me to call the dentist tomorrow afternoon.",
        "The weather was warm, so we had lunch outside in the garden.",
        "I'm learning a new language a little every day.",
        "If it rains again, we'll stay home and cook something together.",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if step == .done {
                        Label("Done", systemImage: "checkmark.circle.fill").font(.lcHeadline).foregroundStyle(LC.Color.success)
                        Text("Capture now keeps your sentences and skips other voices. If it skips something you said, find it under Skipped today and keep it.")
                            .foregroundStyle(LC.Color.textSecondary)
                    } else {
                        Text("Read these out loud in your normal voice. Somewhere quiet works best.")
                            .foregroundStyle(LC.Color.textSecondary)
                        VStack(alignment: .leading, spacing: Space.m) {
                            ForEach(Self.lines, id: \.self) { Text($0).font(.lcBody) }
                        }
                        .lcCard()
                        ProgressView(value: min(seconds / Self.target, 1))
                            .tint(LC.Color.accent)
                            .accessibilityLabel("Voice collected")
                            .accessibilityValue("\(Int(min(seconds / Self.target, 1) * 100)) percent")
                        if let note { Text(note).font(.lcCaption).foregroundStyle(LC.Color.textSecondary) }
                        if step == .listening, !model.transcriber.text.isEmpty {
                            Text(String(model.transcriber.text.suffix(80)))
                                .font(.lcCaption).foregroundStyle(LC.Color.textTertiary).lineLimit(2)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .padding(Space.l)
            }
            .safeAreaInset(edge: .bottom) {
                Group {
                    switch step {
                    case .ready: Button(seconds > 0 ? "Keep reading" : "Start") { Task { await start() } }
                    case .listening: Button("Stop") { Task { await finish() } }
                    case .saving: ProgressView()
                    case .done: Button("Close") { dismiss() }
                    }
                }
                .buttonStyle(.lcPrimary)
                .padding(Space.l)
            }
            .lcGroupedBackground()
            .navigationTitle("Your voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step != .done {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { Task { await cancel() } } }
                }
            }
            .interactiveDismissDisabled(step == .listening || step == .saving)
        }
    }

    private func start() async {
        note = nil
        await model.holdToTalkBegan()  // borrows the mic from ambient capture
        if model.transcriber.isRunning { _ = await model.transcriber.stop() }
        do {
            try await model.transcriber.start(locale: Locale(identifier: "en-US"), continuous: true, voice: sink)
        } catch {
            note = error.localizedDescription
            await model.holdToTalkEnded()
            return
        }
        step = .listening
        watcher = Task {
            while !Task.isCancelled, step == .listening {
                seconds = VoiceProfile.speechSeconds(sink.all())
                if seconds >= Self.target { await finish(); return }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    private func finish() async {
        guard step == .listening else { return }
        step = .saving
        watcher?.cancel()
        _ = await model.transcriber.stop()
        let frames = sink.all()
        seconds = VoiceProfile.speechSeconds(frames)
        do {
            let profile = try VoiceProfile.enrol(frames)
            model.ownVoice.save(profile)
            model.analytics.track("own_voice_set_up")
            step = .done
        } catch VoiceProfile.EnrolError.needMore(let more) {
            note = "A little more, please. About \(more) more seconds of reading."
            step = .ready
        } catch {
            note = error.localizedDescription
            step = .ready
        }
        await model.holdToTalkEnded()
        if step == .done { await model.capture.restart() }
    }

    private func cancel() async {
        watcher?.cancel()
        if step == .listening {
            step = .ready
            _ = await model.transcriber.stop()
            await model.holdToTalkEnded()
        }
        dismiss()
    }
}

/// Sentences the filter set aside today. "That was me" keeps one and teaches the filter.
struct SkippedSentencesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let skipped = model.ownVoice.skipped
        List {
            if skipped.isEmpty {
                Text("Nothing skipped today.").foregroundStyle(LC.Color.textSecondary)
            }
            ForEach(skipped) { item in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(item.text)
                    HStack {
                        Text(item.spokenAt, style: .time).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                        Spacer()
                        Button("That was me") { keep(item) }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, Space.xs)
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: "That was me") { keep(item) }
            }
        }
        .lcGroupedBackground()
        .navigationTitle("Skipped today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !skipped.isEmpty {
                ToolbarItem(placement: .primaryAction) { Button("Clear") { model.ownVoice.clearSkipped() } }
            }
        }
        .onAppear { model.ownVoice.dropOld() }
    }

    private func keep(_ item: OwnVoice.Skipped) {
        guard let rescued = model.ownVoice.rescue(item) else { return }
        model.capture.keep(rescued.text, spokenAt: rescued.spokenAt)
    }
}
