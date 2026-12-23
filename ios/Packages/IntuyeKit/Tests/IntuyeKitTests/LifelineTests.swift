import XCTest
@testable import IntuyeKit

final class LifelineTests: XCTestCase {
    private func phrase(_ s: String) -> String? { LifelineTrigger.phrase(in: s, language: "Spanish") }

    func testFindsThePhraseInCommonRequests() {
        XCTAssertEqual(phrase("How do I say receipt?"), "receipt")
        XCTAssertEqual(phrase("how do you say I'm running late in Spanish"), "I'm running late")
        XCTAssertEqual(phrase("Hmm, how would I say the bill please"), "the bill please")
        XCTAssertEqual(phrase("What's the word for spoon?"), "spoon")
        XCTAssertEqual(phrase("What is the Spanish word for pharmacy"), "pharmacy")
        XCTAssertEqual(phrase("What's toothache in Spanish?"), "toothache")
        XCTAssertEqual(phrase("how to say “left turn”"), "left turn")
        XCTAssertEqual(phrase("How do I say, um, appointment"), "appointment")
    }

    func testIgnoresOrdinarySpeech() {
        XCTAssertNil(phrase("I don't know how to say no to him"), "a request needs the phrase at the end, and it's long")
        XCTAssertNil(phrase("We went to the market yesterday"))
        XCTAssertNil(phrase("What is going on"))
        XCTAssertNil(phrase("how do I say"))
    }

    func testLongStretchesAreNotRequests() {
        XCTAssertNil(phrase("how do I say that I was thinking we could maybe go to the beach tomorrow if the weather is good"))
    }
}
