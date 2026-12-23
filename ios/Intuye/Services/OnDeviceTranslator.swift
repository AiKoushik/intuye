import Foundation
import FoundationModels
import IntuyeKit

/// Short translations on the phone when the coach can't be reached (P9). Uses Apple's on-device model through the
/// Foundation Models framework, so nothing is sent anywhere. It only translates: questions, lessons and the
/// word by word alignment need the coach. See docs/05-architecture.md, Model routing.
@MainActor
enum OnDeviceTranslator {
    /// Learners can turn it off in Settings, Offline.
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: "coach.offline") as? Bool ?? true }

    /// Whether this iPhone could ever do it (Apple Intelligence hardware), for showing the setting at all.
    static var isSupportedDevice: Bool {
        if case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability { return false }
        return true
    }

    /// Ready now, for this language.
    static func isReady(for languageCode: String) -> Bool {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { return false }
        let wanted = Locale.Language(identifier: languageCode).languageCode
        return model.supportedLanguages.contains { $0.languageCode == wanted }
    }

    /// Why it can't help right now, in plain words, or nil when it can.
    static func unavailableReason(for languageCode: String) -> String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return isReady(for: languageCode) ? nil : "This language isn't available on this iPhone yet."
        case .unavailable(.deviceNotEligible): return "This iPhone can't run Apple's on-device model."
        case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in Settings to translate offline."
        case .unavailable(.modelNotReady): return "Apple's on-device model is still downloading."
        case .unavailable: return "Apple's on-device model isn't available right now."
        }
    }

    /// Translates mixed or English sentences into the language being learned, and that language into English.
    static func translate(_ sentence: String, language: String, variety: String) async throws -> CoachResult {
        let instructions = """
        You help someone learning \(language) (\(variety)). They say a short sentence, often mixing English and \(language).
        If any of it is English, give the whole sentence in natural, everyday \(language), keeping their own \(language) words \
        where they were already right. If it is all \(language) already, give it in English.
        Keep it as short as what they said. Don't explain, don't add anything.
        """
        let session = LanguageModelSession(instructions: instructions)
        let reply = try await session.respond(to: sentence, generating: OfflineTranslation.self).content
        let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw OfflineError.empty }
        return CoachResult(intent: reply.direction == "to_native" ? .toNative : .toTarget, source: sentence, close: text)
    }

    enum OfflineError: LocalizedError {
        case empty
        var errorDescription: String? { "The offline translator had nothing to say. Try again when you're back online." }
    }
}

/// What the on-device model fills in.
@Generable
struct OfflineTranslation {
    @Guide(description: "to_target when the translation is in the language being learned, to_native when it is in English",
           .anyOf(["to_target", "to_native"]))
    var direction: String
    @Guide(description: "The translation only, as natural everyday speech, one or two sentences")
    var text: String
}
