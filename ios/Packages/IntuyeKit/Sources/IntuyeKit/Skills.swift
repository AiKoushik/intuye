import Foundation

// MARK: Skills, XP and perks (backend/app/skills)

/// What one action earned. Every response that earns XP carries one as `xp`.
public struct XPAward: Codable, Sendable, Hashable {
    public let skill: String
    public let gained: Int
    public let level: Int?
    public let into: Int?
    public let needed: Int?
    public let levelUp: Bool?
    public let characterLevel: Int?
    public let characterUp: Bool?
    public let capped: Bool?
}

struct XPEnvelope: Decodable { let xp: XPAward? }

public struct CharacterInfo: Codable, Sendable, Hashable {
    public let level: Int
    public let xp: Int
    public let into: Int
    public let needed: Int
    public let perkPoints: Int
    public let xpThisWeek: Int
}

public struct SkillInfo: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let tint: String
    public let about: String
    public let level: Int
    public let xp: Int
    public let into: Int
    public let needed: Int
    public let max: Int
}

public enum PerkState: String, Codable, Sendable { case locked, available, unlocked }

public struct PerkInfo: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let skill: String
    public let name: String
    public let about: String
    public let level: Int
    public let requires: String?
    public let state: PerkState
    public let enabled: Bool
}

public struct UsageInfo: Codable, Sendable, Hashable {
    public let sentences: Int
    public let questions: Int
    public let scenes: Int
    public let rehearsals: Int
    public let reviews: Int
    public let drills: Int
    public let lessons: Int
    public let checksRight: Int
}

public struct SkillsState: Codable, Sendable, Hashable {
    public let character: CharacterInfo
    public let skills: [SkillInfo]
    public let perks: [PerkInfo]
    public let modes: [String: Bool]
    public let usage: UsageInfo
}

public struct MinimalPair: Codable, Sendable, Hashable { public let a: String; public let b: String; public let differs: String }
public struct PairsDTO: Codable, Sendable { public let voice: String; public let pairs: [MinimalPair] }
public struct Twister: Codable, Sendable, Hashable { public let target: String; public let en: String }
public struct TwistersDTO: Codable, Sendable { public let voice: String; public let twisters: [Twister] }

/// Pop quiz perk: one check a day on Today.
public struct PopQuiz: Codable, Sendable, Hashable {
    public let lessonId: String
    public let title: String
    public let pattern: String
    public let check: LessonCheck
}

public struct LessonLink: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let pattern: String
}

/// POST /v1/coach/stream, as it arrives.
public enum CoachStreamEvent: Sendable {
    case intent(CoachIntent)
    case partial(field: String, text: String)
    case done(CoachResult)
}


/// GET /about: the server's name, version and whether it offers test sign-in.
public struct AboutDTO: Codable, Sendable, Equatable {
    public let name: String
    public let version: String?
    public let testSignIn: Bool?
    public init(name: String, version: String?, testSignIn: Bool?) { self.name = name; self.version = version; self.testSignIn = testSignIn }
}
