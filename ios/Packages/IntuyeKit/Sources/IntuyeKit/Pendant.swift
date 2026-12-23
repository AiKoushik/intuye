import Foundation

// Pendant microphones (H10). Omi and compatible wearables stream audio over Bluetooth LE: a codec id in one
// characteristic, and notifications of [packet number (2 bytes, little endian)][index (1 byte)][payload] in another.
// A packet longer than the Bluetooth MTU is split over notifications with rising indexes. Each whole packet is one
// codec frame. See https://docs.omi.me/doc/developer/Protocol.

/// The Bluetooth identifiers the pendant uses.
public enum PendantGATT {
    public static let service = "19B10000-E8F2-537E-4F6C-D104768A1214"
    public static let audio = "19B10001-E8F2-537E-4F6C-D104768A1214"
    public static let codec = "19B10002-E8F2-537E-4F6C-D104768A1214"
    public static let batteryService = "180F"
    public static let batteryLevel = "2A19"
}

/// How the pendant encodes its audio, from the first byte of the codec characteristic.
public enum PendantCodec: Equatable, Sendable {
    case pcm16(sampleRate: Double)
    case muLaw(sampleRate: Double)
    /// Opus at 16 kHz, `frameSamples` per frame (160 on the developer kit, 320 on the consumer device).
    case opus(frameSamples: Int)
    case unsupported(UInt8)

    public init(id: UInt8) {
        switch id {
        case 0: self = .pcm16(sampleRate: 16_000)
        case 1: self = .pcm16(sampleRate: 8_000)       // firmware before 1.0.3
        case 10: self = .muLaw(sampleRate: 16_000)
        case 11: self = .muLaw(sampleRate: 8_000)
        case 20: self = .opus(frameSamples: 160)
        case 21: self = .opus(frameSamples: 320)
        default: self = .unsupported(id)
        }
    }

    public var sampleRate: Double {
        switch self {
        case .pcm16(let r), .muLaw(let r): r
        case .opus, .unsupported: 16_000
        }
    }

    public var isSupported: Bool { if case .unsupported = self { return false } else { return true } }
}

/// Puts notification fragments back together into whole codec frames.
public struct PendantPacketAssembler: Sendable {
    private var packet: Int?
    private var nextIndex = 0
    private var buffer = Data()
    /// Packets dropped because a fragment went missing (Bluetooth can lose notifications).
    public private(set) var dropped = 0

    public init() {}

    /// Adds one notification and returns any frames it completed. A frame is complete when the next packet starts.
    public mutating func add(_ notification: Data) -> [Data] {
        guard notification.count > 3 else { return [] }
        let bytes = [UInt8](notification)
        let number = Int(bytes[0]) | Int(bytes[1]) << 8
        let index = Int(bytes[2])
        let payload = Data(bytes[3...])
        var done: [Data] = []
        if index == 0 {
            if packet != nil, !buffer.isEmpty { done.append(buffer) }
            packet = number; nextIndex = 1; buffer = payload
        } else if number == packet && index == nextIndex {
            buffer.append(payload); nextIndex += 1
        } else {
            // A fragment out of order or from a packet whose start we missed: throw that packet away.
            if packet != nil { dropped += 1 }
            packet = nil; buffer = Data(); nextIndex = 0
        }
        return done
    }

    /// The frame still being collected, e.g. when the stream stops.
    public mutating func flush() -> Data? {
        defer { packet = nil; buffer = Data(); nextIndex = 0 }
        return packet != nil && !buffer.isEmpty ? buffer : nil
    }
}

/// Turns PCM and mu-law frames into samples between -1 and 1. Opus is decoded by the system on the phone.
public enum PendantDecoder {
    /// Little endian 16-bit samples.
    public static func pcm16(_ data: Data) -> [Float] {
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count - 1, by: 2).map { i in
            Float(Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)) / 32_768
        }
    }

    /// ITU-T G.711 mu-law.
    public static func muLaw(_ data: Data) -> [Float] {
        data.map { byte in
            let u = ~byte
            let sign = u & 0x80, exponent = Int((u >> 4) & 0x07), mantissa = Int(u & 0x0F)
            let magnitude = ((mantissa << 3) + 0x84) << exponent - 0x84
            return Float(sign != 0 ? -magnitude : magnitude) / 32_768
        }
    }
}
