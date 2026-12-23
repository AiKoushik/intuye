import XCTest
@testable import IntuyeKit

final class PendantTests: XCTestCase {
    private func note(_ number: Int, _ index: Int, _ payload: [UInt8]) -> Data {
        Data([UInt8(number & 0xFF), UInt8(number >> 8), UInt8(index)] + payload)
    }

    func testCodecIds() {
        XCTAssertEqual(PendantCodec(id: 0), .pcm16(sampleRate: 16_000))
        XCTAssertEqual(PendantCodec(id: 1).sampleRate, 8_000)
        XCTAssertEqual(PendantCodec(id: 20), .opus(frameSamples: 160))
        XCTAssertEqual(PendantCodec(id: 21), .opus(frameSamples: 320))
        XCTAssertFalse(PendantCodec(id: 99).isSupported)
    }

    func testWholePacketsComeOutWhenTheNextOneStarts() {
        var a = PendantPacketAssembler()
        XCTAssertEqual(a.add(note(1, 0, [1, 2])), [])
        XCTAssertEqual(a.add(note(2, 0, [3])), [Data([1, 2])])
        XCTAssertEqual(a.flush(), Data([3]))
        XCTAssertNil(a.flush())
    }

    func testFragmentsAreJoined() {
        var a = PendantPacketAssembler()
        _ = a.add(note(300, 0, [1, 2]))
        _ = a.add(note(300, 1, [3, 4]))
        _ = a.add(note(300, 2, [5]))
        XCTAssertEqual(a.add(note(301, 0, [9])), [Data([1, 2, 3, 4, 5])])
    }

    func testAPacketWithAMissingFragmentIsDropped() {
        var a = PendantPacketAssembler()
        _ = a.add(note(7, 0, [1]))
        XCTAssertEqual(a.add(note(7, 2, [3])), [], "index 1 never arrived")
        XCTAssertEqual(a.dropped, 1)
        XCTAssertEqual(a.add(note(8, 0, [4])), [], "nothing pending after the drop")
        XCTAssertEqual(a.flush(), Data([4]))
    }

    func testPCM16IsLittleEndian() {
        let s = PendantDecoder.pcm16(Data([0x00, 0x40, 0x00, 0xC0, 0xFF, 0x7F]))
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s[0], 0.5, accuracy: 1e-6)
        XCTAssertEqual(s[1], -0.5, accuracy: 1e-6)
        XCTAssertEqual(s[2], 32_767.0 / 32_768.0, accuracy: 1e-6)
    }

    func testMuLawMatchesG711() {
        let s = PendantDecoder.muLaw(Data([0xFF, 0x7F, 0x00, 0x80]))
        XCTAssertEqual(s[0], 0, accuracy: 1e-6)        // silence
        XCTAssertEqual(s[1], 0, accuracy: 1e-6)        // negative zero
        XCTAssertEqual(s[2], -32_124.0 / 32_768.0, accuracy: 1e-6)
        XCTAssertEqual(s[3], 32_124.0 / 32_768.0, accuracy: 1e-6)
    }
}
