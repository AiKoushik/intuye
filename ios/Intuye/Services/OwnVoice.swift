import Foundation
import IntuyeKit

/// The own-voice filter (H6): the learner's voiceprint, whether it's on, and the sentences it skipped today.
/// Everything here stays on this iPhone: the files are left out of backups and deleted with "Delete my voice",
/// signing out or deleting the account. The method and its limits are in docs/research/own-voice.
@MainActor
@Observable
final class OwnVoice {
    struct Skipped: Codable, Identifiable, Hashable {
        var id = UUID()
        var text: String
        var spokenAt: Date
        var print: VoicePrint?
        var score: Float

        static func == (a: Skipped, b: Skipped) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }
    }

    private(set) var profile: VoiceProfile?
    private(set) var skipped: [Skipped] = []
    var isOn: Bool { didSet { UserDefaults.standard.set(isOn, forKey: "ownVoice.on") } }
    var strictness: VoiceStrictness { didSet { UserDefaults.standard.set(strictness.rawValue, forKey: "ownVoice.strictness") } }

    /// On and set up: capture should check each sentence.
    var isActive: Bool { isOn && profile != nil }

    private let profileURL: URL
    private let skippedURL: URL

    init(directory: URL? = nil) {
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        profileURL = dir.appendingPathComponent("voice-profile.json")
        skippedURL = dir.appendingPathComponent("voice-skipped.json")
        isOn = UserDefaults.standard.object(forKey: "ownVoice.on") as? Bool ?? true
        strictness = VoiceStrictness(rawValue: UserDefaults.standard.string(forKey: "ownVoice.strictness") ?? "") ?? .balanced
        profile = (try? Data(contentsOf: profileURL)).flatMap { try? VoiceJSON.decoder().decode(VoiceProfile.self, from: $0) }
        skipped = (try? Data(contentsOf: skippedURL)).flatMap { try? VoiceJSON.decoder().decode([Skipped].self, from: $0) } ?? []
        dropOld()
    }

    /// Keep or skip a sentence, from the frames of audio it was heard in.
    func judge(_ frames: [VoiceFrame]) -> (verdict: VoiceVerdict, print: VoicePrint?) {
        let print = VoicePrint.make(frames)
        guard let profile, isOn else { return (VoiceVerdict(keep: true, score: 0, threshold: 0), print) }
        return (profile.judge(print, strictness: strictness), print)
    }

    /// Saves a new profile from enrolment and turns the filter on.
    func save(_ new: VoiceProfile) {
        profile = new
        isOn = true
        write(new, to: profileURL)
    }

    /// Remembers a skipped sentence until midnight, so it can be rescued.
    func skip(_ text: String, at date: Date, print: VoicePrint?, score: Float) {
        dropOld()
        skipped.insert(Skipped(text: text, spokenAt: date, print: print, score: score), at: 0)
        if skipped.count > 100 { skipped.removeLast(skipped.count - 100) }
        write(skipped, to: skippedURL)
    }

    /// "That was me": forgets the skip and learns from it. Returns the sentence so capture can keep it.
    func rescue(_ item: Skipped) -> Skipped? {
        guard let i = skipped.firstIndex(of: item) else { return nil }
        let rescued = skipped.remove(at: i)
        write(skipped, to: skippedURL)
        if let print = rescued.print, var p = profile {
            p.adapt(print)
            profile = p
            write(p, to: profileURL)
        }
        return rescued
    }

    /// Clears the skipped list.
    func clearSkipped() {
        skipped = []
        try? FileManager.default.removeItem(at: skippedURL)
    }

    /// Deletes the voiceprint and everything skipped.
    func delete() {
        profile = nil
        clearSkipped()
        try? FileManager.default.removeItem(at: profileURL)
    }

    /// Skipped sentences only live until the end of the day they were heard.
    func dropOld(now: Date = Date()) {
        let before = skipped.count
        skipped.removeAll { !Calendar.current.isDate($0.spokenAt, inSameDayAs: now) }
        if skipped.count != before { write(skipped, to: skippedURL) }
    }

    private func write(_ value: some Encodable, to url: URL) {
        guard let data = try? VoiceJSON.encoder().encode(value) else { return }
        // Readable while locked after the first unlock, because capture runs in the background.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }
}
