import AVFoundation
import CoreMedia
import Foundation
import IntuyeKit
import Speech

enum CaptureError: LocalizedError {
    case micDenied, noAudioFormat, unsupportedLocale
    var errorDescription: String? {
        switch self {
        case .micDenied: "Microphone access is off. Turn it on in Settings to talk to your coach."
        case .noAudioFormat: "This iPhone can't transcribe right now. Try typing instead."
        case .unsupportedLocale: "On-device speech isn't available for this language yet."
        }
    }
}

/// On-device transcription with SpeechAnalyzer + SpeechTranscriber (iOS 26). Audio never leaves the phone.
/// Used for hold-to-talk (Say, Review, Rehearse) and, continuously, by AmbientCapture.
@MainActor
@Observable
final class LiveTranscriber {
    private(set) var text = ""
    private(set) var isRunning = false
    private(set) var level: Float = 0

    /// Called for each finalised segment with where it sits in the audio, in seconds from the start
    /// (ambient capture turns these into moments, and the own-voice filter checks who said them).
    var onFinal: ((_ text: String, _ start: Double, _ end: Double) -> Void)?

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var external: ExternalAudio?
    private var finalized = ""

    /// `voice`, when given, also receives the audio as 16 kHz samples for the own-voice filter (H6).
    /// `external` takes audio from somewhere other than the iPhone's microphone, such as a pendant (H10).
    func start(locale: Locale, continuous: Bool = false, voice: VoiceFrameSink? = nil, external: ExternalAudio? = nil) async throws {
        guard !isRunning else { return }
        if external == nil {
            guard await AVAudioApplication.requestRecordPermission() else { throw CaptureError.micDenied }
        }
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw CaptureError.unsupportedLocale }

        let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults], attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw CaptureError.noAudioFormat
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()

        let levelSink: @Sendable (Float) -> Void = { [weak self] level in Task { @MainActor in self?.level = level } }
        if let external {
            guard let converter = AVAudioConverter(from: external.format, to: format) else { throw CaptureError.noAudioFormat }
            let voiceTap = voice.flatMap { sink -> VoiceTap? in
                guard let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: VoiceFeatureExtractor.sampleRate, channels: 1, interleaved: false),
                      let c = AVAudioConverter(from: external.format, to: f) else { return nil }
                return VoiceTap(sink: sink, converter: c, format: f)
            }
            let tap = Self.makeTap(converter: converter, outFormat: format, continuation: continuation, voice: voiceTap, level: levelSink)
            external.attach { buffer in tap(buffer, AVAudioTime(sampleTime: 0, atRate: buffer.format.sampleRate)) }
            try await analyzer.start(inputSequence: stream)
            self.external = external
            begin(analyzer, continuation, transcriber)
            return
        }

        let session = AVAudioSession.sharedInstance()
        // Earbuds work for both: their mic for whispering (HFP) and their speaker for replies (A2DP where it can).
        try session.setCategory(.playAndRecord, mode: continuous ? .default : .spokenAudio,
                                options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
        try session.setActive(true)

        let node = engine.inputNode
        let inputFormat = node.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: format) else { throw CaptureError.noAudioFormat }
        let voiceTap = voice.flatMap { sink -> VoiceTap? in
            guard let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: VoiceFeatureExtractor.sampleRate, channels: 1, interleaved: false),
                  let c = AVAudioConverter(from: inputFormat, to: f) else { return nil }
            return VoiceTap(sink: sink, converter: c, format: f)
        }
        node.installTap(onBus: 0, bufferSize: 4096, format: inputFormat,
                        block: Self.makeTap(converter: converter, outFormat: format, continuation: continuation, voice: voiceTap) { [weak self] level in
                            Task { @MainActor in self?.level = level }
                        })
        engine.prepare()
        try engine.start()
        try await analyzer.start(inputSequence: stream)
        begin(analyzer, continuation, transcriber)
    }

    /// Keeps the session and reads results, whichever source the audio comes from.
    private func begin(_ analyzer: SpeechAnalyzer, _ continuation: AsyncStream<AnalyzerInput>.Continuation, _ transcriber: SpeechTranscriber) {
        self.analyzer = analyzer
        self.input = continuation
        text = ""; finalized = ""; isRunning = true

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self else { return }
                    let chunk = String(result.text.characters)
                    if result.isFinal {
                        self.finalized += chunk
                        self.text = self.finalized
                        let trimmed = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                        let start = result.range.start.seconds, end = result.range.end.seconds
                        if !trimmed.isEmpty {
                            self.onFinal?(trimmed, start.isFinite ? start : 0, end.isFinite ? end : 0)
                        }
                    } else {
                        self.text = self.finalized + chunk
                    }
                }
            } catch {
                // Analyzer finished or failed; whatever was transcribed so far is kept.
            }
        }
    }

    /// Stops listening and returns everything transcribed in this session.
    @discardableResult
    func stop() async -> String {
        guard isRunning else { return text }
        if let external {
            external.detach()
            self.external = nil
        } else {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        input?.finish()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await resultsTask?.value
        analyzer = nil; input = nil; resultsTask = nil
        isRunning = false; level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The own-voice filter's copy of the audio: converted to 16 kHz mono and summarised by the sink.
    struct VoiceTap {
        let sink: VoiceFrameSink
        let converter: AVAudioConverter
        let format: AVAudioFormat
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    nonisolated private static func makeTap(converter: AVAudioConverter, outFormat: AVAudioFormat,
                                            continuation: AsyncStream<AnalyzerInput>.Continuation,
                                            voice: VoiceTap?,
                                            level: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            if let data = buffer.floatChannelData?[0] {
                let n = Int(buffer.frameLength)
                var sum: Float = 0
                for i in 0..<n { sum += data[i] * data[i] }
                level(min(1, sqrt(sum / Float(max(n, 1))) * 8))
            }
            if let out = convert(buffer, with: converter, to: outFormat) {
                continuation.yield(AnalyzerInput(buffer: out))
            }
            if let voice, let out = convert(buffer, with: voice.converter, to: voice.format), let data = out.floatChannelData?[0] {
                voice.sink.append(Array(UnsafeBufferPointer(start: data, count: Int(out.frameLength))))
            }
        }
    }

    nonisolated private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter,
                                            to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}

/// Audio pushed in from another source than the iPhone's microphone, e.g. a pendant (H10). Thread safe: the source
/// pushes buffers from its own queue, the transcriber attaches and detaches.
final class ExternalAudio: @unchecked Sendable {
    /// Float32, mono, non-interleaved, at the source's sample rate.
    let format: AVAudioFormat
    private let lock = NSLock()
    private var feed: ((AVAudioPCMBuffer) -> Void)?

    init(format: AVAudioFormat) { self.format = format }

    func push(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let f = feed; lock.unlock()
        f?(buffer)
    }

    fileprivate func attach(_ feed: @escaping (AVAudioPCMBuffer) -> Void) { lock.lock(); self.feed = feed; lock.unlock() }
    fileprivate func detach() { lock.lock(); feed = nil; lock.unlock() }
}
