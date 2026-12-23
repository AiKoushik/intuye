import XCTest
@testable import IntuyeKit

/// The own-voice filter on synthetic voices: a pulse train through formant resonators, with a different pitch,
/// vocal tract length and spectral tilt per speaker. Real speech varies far more; these check the mechanics.
final class VoicePrintTests: XCTestCase {
    private let sr = Float(VoiceFeatureExtractor.sampleRate)

    func testFFTFindsASine() {
        let fft = FFT(size: 512)
        var re = (0..<512).map { Float(sin(2 * Double.pi * 32 * Double($0) / 512)) }
        var im = [Float](repeating: 0, count: 512)
        fft.transform(&re, &im)
        let mags = (0..<256).map { re[$0] * re[$0] + im[$0] * im[$0] }
        XCTAssertEqual(mags.firstIndex(of: mags.max()!), 32)
    }

    func testPitchOfAHarmonicTone() {
        let tone = (0..<16_000).map { i -> Float in
            let t = Float(i) / sr
            return (1...8).reduce(Float(0)) { $0 + sin(2 * .pi * 150 * Float($1) * t) / Float($1) } * 0.1
        }
        let frames = VoiceFeatureExtractor().append(tone)
        let pitches = frames.map(\.pitch).filter { $0 > 0 }
        XCTAssertGreaterThan(pitches.count, frames.count / 2)
        XCTAssertEqual(median(pitches), 150, accuracy: 7.5)
    }

    func testExtractorIsTheSameInAnyChunkSize() {
        let x = Synth.voice(f0: 140, alpha: 1, tilt: 0.9, seconds: 1.5, seed: 4)
        let whole = VoiceFeatureExtractor().append(x)
        let e = VoiceFeatureExtractor()
        var parts: [VoiceFrame] = []
        var i = 0
        while i < x.count { let j = min(x.count, i + 1_234); parts += e.append(Array(x[i..<j])); i = j }
        XCTAssertEqual(whole.count, parts.count)
        XCTAssertEqual(whole.last, parts.last)
    }

    func testEnrolmentAsksForMoreSpeech() {
        let frames = VoiceFeatureExtractor().append(Synth.voice(f0: 120, alpha: 1, tilt: 0.9, seconds: 5, seed: 1))
        XCTAssertThrowsError(try VoiceProfile.enrol(frames)) { error in
            guard case VoiceProfile.EnrolError.needMore(let seconds) = error else { return XCTFail("\(error)") }
            XCTAssertGreaterThan(seconds, 0)
        }
    }

    func testKeepsYourVoiceAndSkipsOthers() throws {
        XCTAssertGreaterThan(VoiceProfile.speechSeconds(Self.enrolmentFrames), 16)
        let profile = try Self.enrolled()
        XCTAssertGreaterThanOrEqual(profile.samples, VoiceProfile.minimumChunks)
        XCTAssertGreaterThanOrEqual(profile.threshold, 2.5)

        let yourVoice = keepRate(profile, Synth.voice(f0: 120, alpha: 1, tilt: 0.9, seconds: 10, seed: 7))
        let yourQuieterVoice = keepRate(profile, Synth.voice(f0: 120, alpha: 1, tilt: 0.9, seconds: 10, seed: 8).map { $0 * 0.25 })
        let someoneElse = keepRate(profile, Synth.voice(f0: 210, alpha: 1.15, tilt: 0.85, seconds: 10, seed: 3))
        let youOnTV = keepRate(profile, Synth.farAway(Synth.voice(f0: 120, alpha: 1, tilt: 0.9, seconds: 10, seed: 9), seed: 2))
        let someoneOnTV = keepRate(profile, Synth.farAway(Synth.voice(f0: 210, alpha: 1.15, tilt: 0.85, seconds: 10, seed: 5), seed: 6))

        XCTAssertGreaterThanOrEqual(yourVoice, 0.7, "your own sentences are kept")
        XCTAssertGreaterThanOrEqual(yourQuieterVoice, 0.7, "a phone further away still keeps you")
        XCTAssertLessThanOrEqual(someoneElse, 0.4, "another voice is mostly skipped")
        XCTAssertLessThanOrEqual(youOnTV, 0.25, "a far, reverberant source is skipped")
        XCTAssertLessThanOrEqual(someoneOnTV, 0.25)
    }

    func testStrictnessMovesTheLine() throws {
        let profile = try Self.enrolled()
        let print = try XCTUnwrap(VoicePrint.make(VoiceFeatureExtractor().append(Synth.voice(f0: 150, alpha: 1.05, tilt: 0.9, seconds: 2, seed: 11))))
        let relaxed = profile.judge(print, strictness: .relaxed), strict = profile.judge(print, strictness: .strict)
        XCTAssertEqual(relaxed.score, strict.score)
        XCTAssertGreaterThan(relaxed.threshold, strict.threshold)
    }

    func testNothingToGoOnIsKept() throws {
        let profile = try Self.enrolled()
        XCTAssertTrue(profile.judge(nil).keep)
        XCTAssertNil(VoicePrint.make([VoiceFrame]()))
    }

    func testThatWasMeAdaptsTheProfile() throws {
        var profile = try Self.enrolled()
        let mine = try XCTUnwrap(VoicePrint.make(VoiceFeatureExtractor().append(Synth.voice(f0: 128, alpha: 1.02, tilt: 0.9, seconds: 3, seed: 12))))
        let before = profile.distance(mine), samples = profile.samples
        profile.adapt(mine)
        XCTAssertEqual(profile.samples, samples + 1)
        XCTAssertLessThan(profile.distance(mine), before)
    }

    func testProfileAndPrintSurviveJSONWithNoPitch() throws {
        var profile = try Self.enrolled()
        profile.mean[VoicePrint.dimensions - 1] = .nan
        let data = try VoiceJSON.encoder().encode(profile)
        let back = try VoiceJSON.decoder().decode(VoiceProfile.self, from: data)
        XCTAssertTrue(back.mean.last!.isNaN)
        XCTAssertEqual(back.threshold, profile.threshold)
        XCTAssertEqual(Array(back.mean.dropLast()), Array(profile.mean.dropLast()))
    }

    func testSinkReturnsTheFramesForATimeRange() {
        let sink = VoiceFrameSink(seconds: 2)
        let x = Synth.voice(f0: 120, alpha: 1, tilt: 0.9, seconds: 4, seed: 2)
        var i = 0
        while i < x.count { let j = min(x.count, i + 4_096); sink.append(Array(x[i..<j])); i = j }
        let total = x.count / VoiceFeatureExtractor.hop
        let end = Double(total) * 0.01
        XCTAssertEqual(sink.frames(from: end - 1, to: end).count, 100, accuracy: 4)
        XCTAssertTrue(sink.frames(from: 0, to: 0.5).isEmpty, "older than the kept window")
        XCTAssertLessThanOrEqual(sink.all().count, 250)
    }

    // MARK: helpers

    /// 32 seconds of "you" reading, made once: the extractor is slow in a debug build.
    private static let enrolmentFrames = VoiceFeatureExtractor().append(Synth.voice(f0: 120, alpha: 1, tilt: 0.9, seconds: 32, seed: 1))
    private static var cached: VoiceProfile?
    private static func enrolled() throws -> VoiceProfile {
        if let cached { return cached }
        let p = try VoiceProfile.enrol(enrolmentFrames)
        cached = p
        return p
    }

    /// Share of 1.5 s pieces the profile keeps.
    private func keepRate(_ profile: VoiceProfile, _ audio: [Float]) -> Double {
        let frames = VoiceFeatureExtractor().append(audio)
        var kept = 0, total = 0
        for start in stride(from: 0, through: frames.count - 150, by: 150) {
            total += 1
            if profile.judge(VoicePrint.make(frames[start ..< start + 150])).keep { kept += 1 }
        }
        return total == 0 ? 0 : Double(kept) / Double(total)
    }
}

/// Synthetic speech for the tests.
enum Synth {
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func uniform(_ a: Float, _ b: Float) -> Float { Float.random(in: a..<b, using: &self) }
        mutating func gaussian() -> Float {
            let u = max(Float.random(in: 0..<1, using: &self), 1e-7), v = Float.random(in: 0..<1, using: &self)
            return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
        }
    }

    static let sr: Float = 16_000
    static let vowels: [[Float]] = [[730, 1090, 2440], [270, 2290, 3010], [300, 870, 2240], [530, 1840, 2480], [570, 840, 2410]]

    static func rms(_ x: [Float]) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))).squareRoot() }

    static func resonate(_ x: [Float], _ f: Float, _ bw: Float) -> [Float] {
        let r = exp(-.pi * bw / sr), th = 2 * .pi * f / sr
        let a1 = -2 * r * cos(th), a2 = r * r
        var y = [Float](repeating: 0, count: x.count)
        for n in 0..<x.count {
            let y1: Float = n > 0 ? y[n - 1] : 0, y2: Float = n > 1 ? y[n - 2] : 0
            y[n] = x[n] - a1 * y1 - a2 * y2
        }
        return y.map { $0 * (1 - r) }
    }

    /// Vowels with a wobbling pitch, some hiss and some pauses, at -20 dBFS over a quiet noise floor.
    static func voice(f0: Float, alpha: Float, tilt: Float, seconds: Float, seed: UInt64) -> [Float] {
        var g = Seeded(state: seed)
        var out: [Float] = []
        var t: Float = 0
        while t < seconds {
            let vowel = vowels[Int.random(in: 0..<vowels.count, using: &g)]
            let d = g.uniform(0.12, 0.3), n = Int(d * sr)
            let rate = g.uniform(2, 4), phase0 = g.uniform(0, 6)
            var phase: Float = 0, previous: Float = 0
            var src = [Float](repeating: 0, count: n)
            for i in 0..<n {
                let tt = Float(i) / sr
                phase += f0 * (1 + 0.08 * sin(2 * .pi * rate * tt + phase0)) / sr
                let whole = phase.rounded(.down)
                src[i] = (whole != previous ? 1 : 0) + 0.02 * g.gaussian()
                previous = whole
            }
            var y = [Float](repeating: 0, count: n)
            for i in 0..<n { y[i] = src[i] + tilt * (i > 0 ? y[i - 1] : 0) }
            for (k, formant) in vowel.enumerated() { y = resonate(y, formant * alpha, 60 + 40 * Float(k)) }
            let gain = pow(10, g.uniform(-6, 6) / 20) / max(rms(y), 1e-10)
            for i in 0..<n {
                let tt = Float(i) / sr
                y[i] *= gain * min(1, min(tt / 0.02, (d - tt) / 0.02))
            }
            out += y
            if g.uniform(0, 1) < 0.4 {
                let m = Int(g.uniform(0.05, 0.12) * sr)
                var hiss = (0..<m).map { _ in g.gaussian() }
                for i in stride(from: m - 1, to: 0, by: -1) { hiss[i] -= hiss[i - 1] }
                let s = 0.1 / max(rms(hiss), 1e-10)
                out += hiss.map { $0 * s }
            }
            if g.uniform(0, 1) < 0.3 { out += [Float](repeating: 0, count: Int(g.uniform(0.05, 0.2) * sr)) }
            t += d
        }
        let s: Float = 0.1 / max(rms(out), 1e-10)
        return out.map { $0 * s + 0.000_316 * g.gaussian() }
    }

    /// A TV across the room: 20 dB quieter, with 40 decaying reflections over 0.4 s.
    static func farAway(_ x: [Float], seed: UInt64) -> [Float] {
        var g = Seeded(state: seed)
        var y = x.map { $0 * 3 }
        for _ in 0..<40 {
            let delay = Int(g.uniform(0.005, 0.4) * sr)
            let a = g.gaussian() * exp(-Float(delay) / sr * 6.9 / 0.5)
            guard delay < x.count else { continue }
            for i in delay..<x.count { y[i] += a * x[i - delay] }
        }
        let s = rms(x) / max(rms(y), 1e-10) * 0.1
        return y.map { $0 * s + 0.001 * g.gaussian() }
    }
}
