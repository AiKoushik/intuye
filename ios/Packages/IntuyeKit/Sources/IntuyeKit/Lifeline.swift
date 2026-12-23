import Foundation

/// The live lifeline (R4): in a real conversation, the learner whispers "how do I say ..." in their own language and
/// hears the answer in their earbuds. This finds the phrase they want in a finished sentence, or says there's none.
public enum LifelineTrigger {
    /// The longest phrase worth looking up; anything longer is probably not a request.
    public static let maxWords = 10

    /// The phrase after "how do I say", "how do you say", "what's the word for", "what's ... in <language>" and similar.
    public static func phrase(in sentence: String, language: String) -> String? {
        let lang = NSRegularExpression.escapedPattern(for: language)
        // The request opens the sentence, perhaps after a filler, so "I don't know how to say no" isn't one.
        let start = "^\\s*(?:(?:hmm+|um+|uh+|so|okay|ok|hey|sorry|wait|and|but)[,\\s]+)*"
        let tail = "(?:\\s+in\\s+\(lang))?\\s*[?.!]*\\s*$"
        let patterns = [
            start + "(?:how\\s+(?:do|would|can|should)\\s+(?:i|you|we|one)\\s+say|how\\s+to\\s+say)[,\\s]+(.+?)" + tail,
            start + "what(?:'s|\\s+is)\\s+the\\s+(?:\(lang)\\s+)?(?:word|phrase)\\s+for[,\\s]+(.+?)" + tail,
            start + "what(?:'s|\\s+is)\\s+(.+?)\\s+in\\s+\(lang)\\s*[?.!]*\\s*$",
        ]
        let text = sentence.replacingOccurrences(of: "’", with: "'")
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { continue }
            let phrase = clean(String(text[range]))
            let words = phrase.split(separator: " ").count
            if words >= 1 && words <= maxWords { return phrase }
        }
        return nil
    }

    /// Drops quotes and filler the recogniser keeps, e.g. "um", "like", "the word".
    static func clean(_ s: String) -> String {
        let edges = CharacterSet(charactersIn: " \"'“”‘’,.?!")
        var p = s.trimmingCharacters(in: edges)
        let filler = try? NSRegularExpression(pattern: "^(?:um+|uh+|er+|like|the word|the phrase)[,\\s]+", options: [.caseInsensitive])
        while let f = filler, let m = f.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)), let r = Range(m.range, in: p) {
            p = String(p[r.upperBound...]).trimmingCharacters(in: edges)
        }
        return p
    }
}
