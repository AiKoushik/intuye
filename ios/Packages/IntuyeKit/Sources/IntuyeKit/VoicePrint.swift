import Foundation

// Own-voice filter (H6). A small, on-device voiceprint that tells the learner's own sentences apart from the TV,
// a podcast or people nearby, so ambient capture keeps only what they said. Nothing here leaves the phone.
//
// How it works (docs/research/own-voice):
// 1. Every 10 ms of 16 kHz audio becomes a VoiceFrame: loudness, 12 mel cepstral coefficients and a pitch estimate.
// 2. A stretch of frames becomes a VoicePrint: the mean and spread of the cepstrum over the speech frames, the
//    median pitch and the median loudness.
// 3. Enrolment (about 30 seconds of reading aloud) gives a VoiceProfile: the average print and how much it varies.
// 4. Each captured sentence is scored by its distance from the profile, plus a penalty when it is much quieter than
//    the learner's own voice was during enrolment (a far source such as a TV). Close enough means keep.
//
// It is a classic, lightweight method, much weaker than a neural speaker embedding, so it errs towards keeping, and
// the app lets the learner rescue a skipped sentence ("That was me"), which also adapts the profile.

/// One 10 ms step of audio, summarised.
public struct VoiceFrame: Codable, Sendable, Equatable {
    /// Loudness in dB relative to full scale.
    public var energy: Float
    /// Mel cepstral coefficients c1 to c12.
    public var cepstrum: [Float]
    /// Pitch in Hz, or 0 when the frame isn't voiced.
    public var pitch: Float

    public init(energy: Float, cepstrum: [Float], pitch: Float) {
        self.energy = energy; self.cepstrum = cepstrum; self.pitch = pitch
    }
}

/// Turns 16 kHz mono samples into VoiceFrames, in any chunk sizes.
public final class VoiceFeatureExtractor {
    public static let sampleRate: Double = 16_000
    public static let hop = 160            // 10 ms
    static let frameLength = 400           // 25 ms
    static let pitchWindow = 512           // 32 ms, so the pitch search can reach 60 Hz
    static let fftSize = 512
    static let melCount = 26
    static let cepstrumCount = 12
    static let minLag = 40                 // 400 Hz at 16 kHz (20 at the 8 kHz the pitch search uses)
    static let maxLag = 266                // about 60 Hz
    static let silenceFloor: Float = -65   // quieter frames skip the spectrum and pitch work

    /// Frames produced so far, counting from the first sample.
    public private(set) var frameCount = 0

    private var pending: [Float] = []
    private let window: [Float]
    private let mel: [(start: Int, weights: [Float])]
    private let dct: [[Float]]
    private let fft = FFT(size: VoiceFeatureExtractor.fftSize)

    public init() {
        let n = Self.frameLength
        window = (0..<n).map { 0.54 - 0.46 * Float(cos(2 * Double.pi * Double($0) / Double(n - 1))) }
        mel = Self.melFilters()
        var rows: [[Float]] = []
        let count = Double(Self.melCount), scale = (2 / count).squareRoot()
        for k in 1...Self.cepstrumCount {
            var row: [Float] = []
            for m in 0..<Self.melCount {
                let angle = Double.pi * Double(k) * (Double(m) + 0.5) / count
                row.append(Float(cos(angle) * scale))
            }
            rows.append(row)
        }
        dct = rows
    }

    /// Adds samples and returns every frame that is now complete.
    public func append(_ samples: [Float]) -> [VoiceFrame] {
        pending.append(contentsOf: samples)
        var out: [VoiceFrame] = []
        var start = 0
        while start + Self.pitchWindow <= pending.count {
            out.append(frame(at: start))
            start += Self.hop
        }
        if start > 0 { pending.removeFirst(start) }
        frameCount += out.count
        return out
    }

    private func frame(at start: Int) -> VoiceFrame {
        pending.withUnsafeBufferPointer { buf -> VoiceFrame in
            let x = UnsafeBufferPointer(rebasing: buf[start ..< start + Self.pitchWindow])
            var power: Float = 0
            for i in 0..<Self.frameLength { power += x[i] * x[i] }
            let energy = 10 * log10(power / Float(Self.frameLength) + 1e-12)
            guard energy > Self.silenceFloor else {
                return VoiceFrame(energy: energy, cepstrum: [Float](repeating: 0, count: Self.cepstrumCount), pitch: 0)
            }
            return VoiceFrame(energy: energy, cepstrum: cepstrum(x), pitch: pitch(x))
        }
    }

    /// Pre-emphasis, Hamming window, power spectrum, mel filters, log, DCT.
    private func cepstrum(_ x: UnsafeBufferPointer<Float>) -> [Float] {
        var re = [Float](repeating: 0, count: Self.fftSize)
        var im = [Float](repeating: 0, count: Self.fftSize)
        re[0] = x[0] * window[0]
        for i in 1..<Self.frameLength { re[i] = (x[i] - 0.97 * x[i - 1]) * window[i] }
        fft.transform(&re, &im)
        var power = [Float](repeating: 0, count: Self.fftSize / 2 + 1)
        for k in 0..<power.count { power[k] = re[k] * re[k] + im[k] * im[k] }
        var logMel = [Float](repeating: 0, count: Self.melCount)
        for (m, filter) in mel.enumerated() {
            var e: Float = 0
            for (j, w) in filter.weights.enumerated() { e += w * power[filter.start + j] }
            logMel[m] = log(max(e, 1e-10))
        }
        return dct.map { row in
            var c: Float = 0
            for m in 0..<Self.melCount { c += row[m] * logMel[m] }
            return c
        }
    }

    /// Normalised autocorrelation over 60 to 400 Hz, on the window halved to 8 kHz (a quarter of the work).
    /// Takes the shortest lag whose peak is within 10% of the best, so a period is never mistaken for two.
    private func pitch(_ x: UnsafeBufferPointer<Float>) -> Float {
        let n = Self.pitchWindow / 2, minLag = Self.minLag / 2, maxLag = Self.maxLag / 2, span = n - maxLag
        var y = [Float](repeating: 0, count: n)
        var mean: Float = 0
        for i in 0..<n { y[i] = (x[2 * i] + x[2 * i + 1]) / 2; mean += y[i] }
        mean /= Float(n)
        for i in 0..<n { y[i] -= mean }
        var e0: Float = 0
        for i in 0..<span { e0 += y[i] * y[i] }
        guard e0 > 0 else { return 0 }
        var r = [Float](repeating: 0, count: maxLag + 2)
        y.withUnsafeBufferPointer { p in
            for lag in minLag...maxLag {
                var dot: Float = 0, e1: Float = 0
                for i in 0..<span {
                    let b = p[i + lag]
                    dot += p[i] * b; e1 += b * b
                }
                r[lag] = dot / (e0 * e1 + 1e-12).squareRoot()
            }
        }
        let best = r[minLag...maxLag].max() ?? 0
        guard best > 0.45 else { return 0 }
        for lag in minLag...maxLag where r[lag] >= 0.9 * best && r[lag] >= r[lag - 1] && r[lag] >= r[lag + 1] {
            return Float(Self.sampleRate / 2) / Float(lag)
        }
        return 0
    }

    /// Triangular filters on the mel scale between 100 and 7600 Hz.
    private static func melFilters() -> [(start: Int, weights: [Float])] {
        func toMel(_ f: Double) -> Double { 2595 * log10(1 + f / 700) }
        func fromMel(_ m: Double) -> Double { 700 * (pow(10, m / 2595) - 1) }
        let lo = toMel(100), hi = toMel(7600)
        let bins = (0...(melCount + 1)).map { i -> Double in
            fromMel(lo + (hi - lo) * Double(i) / Double(melCount + 1)) / sampleRate * Double(fftSize)
        }
        return (0..<melCount).map { i -> (start: Int, weights: [Float]) in
            let l = bins[i], c = bins[i + 1], r = bins[i + 2]
            let first = Int(floor(l)) + 1, last = min(Int(ceil(r)) - 1, fftSize / 2)
            guard first <= last else { return (start: max(0, first), weights: []) }
            let weights = (first...last).map { k -> Float in
                let kk = Double(k)
                if kk <= c { return Float(max(0, (kk - l) / (c - l))) }
                return Float(max(0, (r - kk) / (r - c)))
            }
            return (start: first, weights: weights)
        }
    }
}

/// A 512 point radix-2 FFT, in place. Small and dependency free so it runs in tests on any platform.
struct FFT {
    let size: Int
    private let cosTable: [Float]
    private let sinTable: [Float]
    private let reversed: [Int]

    init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        cosTable = (0..<size / 2).map { Float(cos(-2 * Double.pi * Double($0) / Double(size))) }
        sinTable = (0..<size / 2).map { Float(sin(-2 * Double.pi * Double($0) / Double(size))) }
        let bits = size.trailingZeroBitCount
        reversed = (0..<size).map { i -> Int in
            var r = 0, v = i
            for _ in 0..<bits { r = (r << 1) | (v & 1); v >>= 1 }
            return r
        }
    }

    func transform(_ re: inout [Float], _ im: inout [Float]) {
        for i in 0..<size where i < reversed[i] {
            re.swapAt(i, reversed[i]); im.swapAt(i, reversed[i])
        }
        var len = 2
        while len <= size {
            let half = len / 2, step = size / len
            var start = 0
            while start < size {
                for j in 0..<half {
                    let wr = cosTable[j * step], wi = sinTable[j * step]
                    let a = start + j, b = a + half
                    let tr = re[b] * wr - im[b] * wi
                    let ti = re[b] * wi + im[b] * wr
                    re[b] = re[a] - tr; im[b] = im[a] - ti
                    re[a] += tr; im[a] += ti
                }
                start += len
            }
            len <<= 1
        }
    }
}

/// What a stretch of speech sounds like: 25 numbers, plus how loud it was and how many speech frames it had.
public struct VoicePrint: Codable, Sendable, Equatable {
    /// Cepstrum means (12), cepstrum spreads (12) and the median log2 pitch (NaN when nothing was voiced).
    public var values: [Float]
    /// Median loudness of the speech frames, in dBFS.
    public var level: Float
    /// How many speech frames it was made from.
    public var frames: Int

    static let dimensions = VoiceFeatureExtractor.cepstrumCount * 2 + 1
    /// Fewer speech frames than this (0.2 s) and there is nothing to go on.
    static let minimumFrames = 20

    /// The frames that carry speech: within 30 dB of the loud end of the stretch, and not near silence.
    static func speech(_ frames: some Collection<VoiceFrame>) -> [VoiceFrame] {
        guard !frames.isEmpty else { return [] }
        let sorted = frames.map(\.energy).sorted()
        let top = sorted[min(sorted.count - 1, Int(Float(sorted.count - 1) * 0.95))]
        return frames.filter { $0.energy > top - 30 && $0.energy > -60 }
    }

    /// A print of the speech in `frames`, or nil when there is too little speech.
    public static func make(_ frames: some Collection<VoiceFrame>) -> VoicePrint? {
        make(speech: speech(frames))
    }

    static func make(speech: [VoiceFrame]) -> VoicePrint? {
        guard speech.count >= minimumFrames else { return nil }
        let d = VoiceFeatureExtractor.cepstrumCount
        let n = Float(speech.count)
        var mean = [Float](repeating: 0, count: d)
        for f in speech { for i in 0..<d { mean[i] += f.cepstrum[i] } }
        for i in 0..<d { mean[i] /= n }
        var spread = [Float](repeating: 0, count: d)
        for f in speech { for i in 0..<d { let v = f.cepstrum[i] - mean[i]; spread[i] += v * v } }
        for i in 0..<d { spread[i] = (spread[i] / n).squareRoot() }
        let pitches = speech.compactMap { $0.pitch > 0 ? log2($0.pitch) : nil }
        let pitch = pitches.isEmpty ? Float.nan : median(pitches)
        return VoicePrint(values: mean + spread + [pitch], level: median(speech.map(\.energy)), frames: speech.count)
    }
}

/// How strictly the filter judges.
public enum VoiceStrictness: String, Codable, CaseIterable, Sendable, Identifiable {
    case relaxed, balanced, strict
    public var id: String { rawValue }
    public var label: String { ["relaxed": "Relaxed", "balanced": "Balanced", "strict": "Strict"][rawValue]! }
    var factor: Float { self == .relaxed ? 1.6 : self == .strict ? 0.7 : 1 }
}

/// The filter's decision for one sentence.
public struct VoiceVerdict: Sendable, Equatable {
    public var keep: Bool
    /// Distance from the profile, penalty included. Lower is more like you.
    public var score: Float
    /// The score above which a sentence is skipped.
    public var threshold: Float

    public init(keep: Bool, score: Float, threshold: Float) {
        self.keep = keep; self.score = score; self.threshold = threshold
    }
}

/// The learner's voice, learned from about 30 seconds of reading aloud. Stays on the phone.
public struct VoiceProfile: Codable, Sendable, Equatable {
    public enum EnrolError: Error, Equatable {
        /// Not enough speech yet; how many more seconds are needed.
        case needMore(seconds: Int)
    }

    public var version = 1
    public var mean: [Float]
    public var variance: [Float]
    /// Median loudness of the learner's voice during enrolment, in dBFS.
    public var level: Float
    /// Leave-one-out distance that 95% of enrolment chunks stayed under, scaled up for safety.
    public var threshold: Float
    /// Chunks and rescued sentences learned from so far.
    public var samples: Int
    public var created: Date

    /// Speech frames per enrolment chunk (2 s).
    public static let chunkFrames = 200
    /// Chunks needed for a profile (16 s of speech, about 30 s of reading with pauses).
    public static let minimumChunks = 8
    /// Sentences quieter than the enrolment voice by more than this start to look like a far source.
    static let quietAllowance: Float = 12
    /// Shorter than this many speech frames, only loudness decides.
    static let shortFrames = 40

    /// Speech seconds in `frames`, for an enrolment progress bar.
    public static func speechSeconds(_ frames: some Collection<VoiceFrame>) -> Double {
        Double(VoicePrint.speech(frames).count) * Double(VoiceFeatureExtractor.hop) / VoiceFeatureExtractor.sampleRate
    }

    /// Learns a profile from enrolment audio.
    public static func enrol(_ frames: [VoiceFrame], now: Date = Date()) throws -> VoiceProfile {
        let speech = VoicePrint.speech(frames)
        let chunks = stride(from: 0, through: speech.count - chunkFrames, by: chunkFrames).compactMap {
            VoicePrint.make(speech: Array(speech[$0 ..< $0 + chunkFrames]))
        }
        guard chunks.count >= minimumChunks else {
            let missing = (minimumChunks * chunkFrames - speech.count) * VoiceFeatureExtractor.hop
            throw EnrolError.needMore(seconds: max(1, Int((Double(missing) / VoiceFeatureExtractor.sampleRate).rounded(.up))))
        }
        var profile = fit(chunks, now: now)
        let leaveOneOut = chunks.indices.map { i -> Float in
            var others = chunks; others.remove(at: i)
            return fit(others, now: now).distance(chunks[i])
        }.sorted()
        let p95 = leaveOneOut[min(leaveOneOut.count - 1, Int(Float(leaveOneOut.count - 1) * 0.95))]
        profile.threshold = max(2.5, 1.5 * p95)
        return profile
    }

    private static func fit(_ chunks: [VoicePrint], now: Date) -> VoiceProfile {
        let d = VoicePrint.dimensions
        var mean = [Float](repeating: 0, count: d), variance = [Float](repeating: 0, count: d)
        for i in 0..<d {
            let v = chunks.map { $0.values[i] }.filter { !$0.isNaN }
            guard !v.isEmpty else { mean[i] = .nan; variance[i] = 1; continue }
            let m = v.reduce(0, +) / Float(v.count)
            mean[i] = m
            variance[i] = v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Float(v.count)
        }
        // A floor, so a dimension that happened not to move during enrolment can't dominate the distance.
        let usable = variance.filter { $0 > 0 }
        let floor = usable.isEmpty ? 1e-3 : max(1e-4, 0.1 * median(usable))
        variance = variance.map { max($0, floor) }
        return VoiceProfile(mean: mean, variance: variance, level: median(chunks.map(\.level)),
                            threshold: 0, samples: chunks.count, created: now)
    }

    /// Mean squared standardised distance. Short sentences vary more than 2 s chunks, so their spread is widened.
    public func distance(_ print: VoicePrint) -> Float {
        let widen = max(1, Float(Self.chunkFrames) / Float(max(print.frames, 1)))
        var sum: Float = 0, n = 0
        for i in 0..<min(mean.count, print.values.count) {
            let x = print.values[i], m = mean[i]
            guard !x.isNaN, !m.isNaN else { continue }   // no pitch on one side: that dimension says nothing
            sum += (x - m) * (x - m) / (variance[i] * widen); n += 1
        }
        return n == 0 ? 0 : sum / Float(n)
    }

    /// Keep or skip one sentence.
    public func judge(_ print: VoicePrint?, strictness: VoiceStrictness = .balanced) -> VoiceVerdict {
        let limit = threshold * strictness.factor
        guard let print else { return VoiceVerdict(keep: true, score: 0, threshold: limit) }  // nothing to go on: keep
        let quieter = level - print.level
        let penalty = max(0, quieter - Self.quietAllowance) / 4
        if print.frames < Self.shortFrames {
            // Too short for the voiceprint to mean much. Only a clearly far, quiet source is skipped.
            return VoiceVerdict(keep: penalty <= 1, score: penalty, threshold: 1)
        }
        let score = distance(print) + penalty
        return VoiceVerdict(keep: score <= limit, score: score, threshold: limit)
    }

    /// Learns from a sentence the learner said was theirs (implicit enrolment).
    public mutating func adapt(_ print: VoicePrint) {
        guard print.frames >= Self.shortFrames else { return }
        let weight = 1 / Float(min(samples + 1, 50))
        let trust = min(1, Float(print.frames) / Float(Self.chunkFrames))  // a short sentence moves the profile less
        let w = weight * trust
        for i in 0..<min(mean.count, print.values.count) {
            let x = print.values[i]
            guard !x.isNaN else { continue }
            if mean[i].isNaN { mean[i] = x; continue }
            let delta = x - mean[i]
            mean[i] += w * delta
            variance[i] = (1 - w) * (variance[i] + w * delta * delta)
        }
        level += w * (print.level - level)
        samples += 1
    }
}

/// JSON for profiles and prints: a missing pitch is NaN, which plain JSON can't hold.
public enum VoiceJSON {
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return e
    }
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return d
    }
}

func median(_ values: [Float]) -> Float {
    guard !values.isEmpty else { return .nan }
    let s = values.sorted(), mid = s.count / 2
    return s.count % 2 == 0 ? (s[mid - 1] + s[mid]) / 2 : s[mid]
}

/// Collects frames from the audio thread and hands back the ones for a stretch of time.
/// Thread safe: the microphone tap appends, the app reads.
public final class VoiceFrameSink: @unchecked Sendable {
    private let lock = NSLock()
    private let extractor = VoiceFeatureExtractor()
    private var frames: [VoiceFrame] = []
    private var firstIndex = 0
    private let keep: Int
    private let keepAll: Bool

    /// `seconds` of frames are kept (ambient capture). `keepAll` keeps everything (enrolment).
    public init(seconds: Double = 120, keepAll: Bool = false) {
        keep = Int(seconds * VoiceFeatureExtractor.sampleRate) / VoiceFeatureExtractor.hop
        self.keepAll = keepAll
    }

    /// 16 kHz mono samples, from the audio thread.
    public func append(_ samples: [Float]) {
        lock.lock(); defer { lock.unlock() }
        frames.append(contentsOf: extractor.append(samples))
        if !keepAll, frames.count > keep + keep / 4 {
            let drop = frames.count - keep
            frames.removeFirst(drop); firstIndex += drop
        }
    }

    /// The frames between two times, in seconds from the first sample.
    public func frames(from start: Double, to end: Double) -> [VoiceFrame] {
        let step = Double(VoiceFeatureExtractor.hop) / VoiceFeatureExtractor.sampleRate
        lock.lock(); defer { lock.unlock() }
        let a = max(Int((start / step).rounded(.down)) - firstIndex, 0)
        let b = min(Int((end / step).rounded(.up)) - firstIndex, frames.count)
        return a < b ? Array(frames[a..<b]) : []
    }

    /// Everything collected (enrolment).
    public func all() -> [VoiceFrame] {
        lock.lock(); defer { lock.unlock() }
        return frames
    }
}
