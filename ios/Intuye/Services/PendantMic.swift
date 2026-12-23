import AVFoundation
import CoreBluetooth
import Foundation
import IntuyeKit

/// A pendant microphone over Bluetooth LE (H10), e.g. Omi. While one is connected and streaming, ambient capture
/// listens through it instead of the iPhone's microphone. Audio is decoded and transcribed on the phone like any
/// other capture, and only text leaves it. The protocol is in IntuyeKit/Pendant.swift.
@MainActor
@Observable
final class PendantMic: NSObject {
    enum State: Equatable {
        case off, bluetoothOff, scanning, connecting(String), streaming(String), failed(String)
    }
    struct Found: Identifiable, Equatable {
        let id: UUID
        let name: String
        let rssi: Int
    }

    private(set) var state: State = .off
    private(set) var found: [Found] = []
    private(set) var battery: Int?
    /// The audio to hand to the transcriber while streaming.
    private(set) var audio: ExternalAudio?
    /// Called when streaming starts or stops, so capture can switch microphones.
    var onChange: (() -> Void)?

    var isStreaming: Bool { if case .streaming = state { return true } else { return false } }
    var savedName: String? { UserDefaults.standard.string(forKey: "pendant.name") }

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var device: CBPeripheral?
    private var decoder: PendantStreamDecoder?
    private var wantScan = false

    private static let serviceID = CBUUID(string: PendantGATT.service)
    private static let audioID = CBUUID(string: PendantGATT.audio)
    private static let codecID = CBUUID(string: PendantGATT.codec)
    private static let batteryServiceID = CBUUID(string: PendantGATT.batteryService)
    private static let batteryID = CBUUID(string: PendantGATT.batteryLevel)

    /// Reconnects to the last pendant on launch, if there was one. Doesn't ask for Bluetooth otherwise.
    func resume() {
        guard UserDefaults.standard.string(forKey: "pendant.id") != nil else { return }
        ensureCentral()
    }

    func scan() {
        found = []
        wantScan = true
        ensureCentral()
        if central?.state == .poweredOn { startScan() }
    }

    func stopScan() {
        wantScan = false
        central?.stopScan()
        if state == .scanning { state = .off }
    }

    func connect(_ id: UUID) {
        guard let p = peripherals[id] else { return }
        stopScan()
        device = p
        p.delegate = self
        state = .connecting(p.name ?? "Pendant")
        central?.connect(p)
    }

    /// Disconnects and forgets the pendant.
    func forget() {
        if let device { central?.cancelPeripheralConnection(device) }
        device = nil
        UserDefaults.standard.removeObject(forKey: "pendant.id")
        UserDefaults.standard.removeObject(forKey: "pendant.name")
        stopStreaming(.off)
    }

    private func ensureCentral() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    private func startScan() {
        state = .scanning
        central?.scanForPeripherals(withServices: [Self.serviceID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func stopStreaming(_ next: State) {
        let was = isStreaming
        decoder = nil
        audio = nil
        battery = nil
        state = next
        if was { onChange?() }
    }

    fileprivate func start(codec: PendantCodec, name: String) {
        guard codec.isSupported, let decoder = PendantStreamDecoder(codec: codec) else {
            state = .failed("This pendant uses an audio format Intuye can't read yet.")
            return
        }
        self.decoder = decoder
        audio = decoder.output
        state = .streaming(name)
        onChange?()
    }

    fileprivate func received(_ data: Data) {
        decoder?.add(data)
    }
}

// MARK: Bluetooth callbacks (delivered on the main queue)

extension PendantMic: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                if let saved = UserDefaults.standard.string(forKey: "pendant.id").flatMap(UUID.init(uuidString:)),
                   let p = central.retrievePeripherals(withIdentifiers: [saved]).first, device == nil {
                    peripherals[p.identifier] = p
                    connect(p.identifier)
                } else if wantScan {
                    startScan()
                }
            case .poweredOff: stopStreaming(.bluetoothOff)
            case .unauthorized: stopStreaming(.failed("Bluetooth is off for Intuye. Turn it on in Settings, Privacy, Bluetooth."))
            case .unsupported: stopStreaming(.failed("This iPhone can't use Bluetooth LE."))
            default: break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            peripherals[peripheral.identifier] = peripheral
            let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Pendant"
            let item = Found(id: peripheral.identifier, name: name, rssi: RSSI.intValue)
            if let i = found.firstIndex(where: { $0.id == item.id }) { found[i] = item } else { found.append(item) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: "pendant.id")
            UserDefaults.standard.set(peripheral.name ?? "Pendant", forKey: "pendant.name")
            peripheral.discoverServices([Self.serviceID, Self.batteryServiceID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { stopStreaming(.failed(error?.localizedDescription ?? "Couldn't connect to the pendant.")) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard device?.identifier == peripheral.identifier else { return }
            stopStreaming(.connecting(peripheral.name ?? "Pendant"))
            central.connect(peripheral)  // reconnects by itself when the pendant comes back in range
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for service in peripheral.services ?? [] {
                if service.uuid == Self.serviceID { peripheral.discoverCharacteristics([Self.audioID, Self.codecID], for: service) }
                if service.uuid == Self.batteryServiceID { peripheral.discoverCharacteristics([Self.batteryID], for: service) }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                switch c.uuid {
                case Self.codecID, Self.batteryID: peripheral.readValue(for: c)
                default: break
                }
                if c.uuid == Self.batteryID, c.properties.contains(.notify) { peripheral.setNotifyValue(true, for: c) }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let value = characteristic.value else { return }
            switch characteristic.uuid {
            case Self.audioID:
                received(value)
            case Self.codecID:
                guard let id = value.first else { return }
                start(codec: PendantCodec(id: id), name: peripheral.name ?? "Pendant")
                if let audioChar = characteristic.service?.characteristics?.first(where: { $0.uuid == Self.audioID }) {
                    peripheral.setNotifyValue(true, for: audioChar)
                }
            case Self.batteryID:
                battery = value.first.map { Int($0) }
            default:
                break
            }
        }
    }
}

/// Turns notifications into Float32 buffers for the transcriber: PCM and mu-law directly, Opus through the system.
final class PendantStreamDecoder {
    let output: ExternalAudio
    private var assembler = PendantPacketAssembler()
    private let codec: PendantCodec
    private let pcmFormat: AVAudioFormat
    private var opus: AVAudioConverter?
    private var opusFormat: AVAudioFormat?

    init?(codec: PendantCodec) {
        guard let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: codec.sampleRate, channels: 1, interleaved: false) else { return nil }
        self.codec = codec
        pcmFormat = pcm
        output = ExternalAudio(format: pcm)
        if case .opus(let frameSamples) = codec {
            var desc = AudioStreamBasicDescription(mSampleRate: codec.sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
                                                   mBytesPerPacket: 0, mFramesPerPacket: UInt32(frameSamples), mBytesPerFrame: 0,
                                                   mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
            guard let f = AVAudioFormat(streamDescription: &desc), let c = AVAudioConverter(from: f, to: pcm) else { return nil }
            opusFormat = f; opus = c
        }
    }

    func add(_ notification: Data) {
        for frame in assembler.add(notification) { decode(frame) }
    }

    private func decode(_ frame: Data) {
        let samples: [Float]
        switch codec {
        case .pcm16: samples = PendantDecoder.pcm16(frame)
        case .muLaw: samples = PendantDecoder.muLaw(frame)
        case .opus: if let b = decodeOpus(frame) { output.push(b) }; return
        case .unsupported: return
        }
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channel = buffer.floatChannelData?[0] { samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) } }
        output.push(buffer)
    }

    private func decodeOpus(_ frame: Data) -> AVAudioPCMBuffer? {
        guard let opus, let opusFormat, case .opus(let frameSamples) = codec else { return nil }
        let packet = AVAudioCompressedBuffer(format: opusFormat, packetCapacity: 1, maximumPacketSize: frame.count)
        frame.withUnsafeBytes { packet.data.copyMemory(from: $0.baseAddress!, byteCount: frame.count) }
        packet.byteLength = UInt32(frame.count)
        packet.packetCount = 1
        packet.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0,
                                                                          mDataByteSize: UInt32(frame.count))
        guard let out = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(frameSamples)) else { return nil }
        var given = false
        var error: NSError?
        opus.convert(to: out, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return packet
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}
