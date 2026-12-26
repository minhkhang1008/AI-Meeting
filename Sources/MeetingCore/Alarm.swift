import AudioToolbox
import AVFoundation
import CoreAudio

/// A loud repeating sound meant to wake someone up. It turns the Mac's own speakers up while it rings and puts the volume
/// back afterwards. Headphones also get the sound, but their volume is never raised, because that could hurt.
@MainActor
public final class Alarm {
    public static let sounds = ["Dồn dập", "Còi hú", "Nhịp đều"]
    private var players: [AVAudioPlayer] = []
    private var restore: (device: AudioObjectID, volume: Float, muted: UInt32, raisedTo: Float)?

    public init() {}
    public var isRinging: Bool { !players.isEmpty }

    /// - Parameter gain: lowers the sound itself; tests use it to stay quiet.
    public func start(_ config: Config, gain: Float = 1) throws {
        stop()
        let speakers = Output.speakers, current = Output.current
        var targets = [current].compactMap { $0 }
        if let speakers, config.alarmThroughSpeakers || speakers == current {
            if speakers != current { targets.append(speakers) }
            let volume = Float(min(max(config.alarmVolume, 1), 100) / 100)
            if let before = Output.volume(speakers) {
                restore = (speakers, before, Output.muted(speakers), volume)
                Output.set(speakers, volume: volume, muted: 0)
            }
        }
        let sound = Self.wave(config.alarmSound)
        for device in targets {
            guard let player = try? AVAudioPlayer(data: sound) else { continue }
            if device != current { player.currentDevice = Output.uid(device) }
            player.numberOfLoops = -1
            player.volume = gain
            if player.play() { players.append(player) }
        }
        if players.isEmpty { stop(); throw AppError("Không phát được chuông báo thức.") }
    }

    public func stop() {
        players.forEach { $0.stop() }
        players = []
        // If the user turned the volume while it rang, that choice stays.
        if let r = restore, let now = Output.volume(r.device), abs(now - r.raisedTo) < 0.03 {
            Output.set(r.device, volume: r.volume, muted: r.muted)
        }
        restore = nil
    }

    /// One loop of the sound as a WAV file.
    static func wave(_ name: String) -> Data {
        let rate = 44_100.0
        var samples: [Float] = []
        func tone(_ seconds: Double, _ from: Double, _ to: Double? = nil) {
            let count = Int(seconds * rate)
            var phase = 0.0
            for i in 0..<count {
                let t = Double(i) / Double(count)
                phase += 2 * .pi * (from + ((to ?? from) - from) * t) / rate
                // Added overtones cut through better than a pure tone on small speakers.
                let value = sin(phase) + 0.5 * sin(3 * phase) + 0.25 * sin(5 * phase)
                let edge = min(1, Double(min(i, count - i)) / (0.004 * rate))
                samples.append(Float(value * edge * 0.6))
            }
        }
        func pause(_ seconds: Double) { samples += [Float](repeating: 0, count: Int(seconds * rate)) }
        switch name {
        case "Còi hú": tone(0.6, 700, 1_500); tone(0.6, 1_500, 700)
        case "Nhịp đều": tone(0.5, 1_000); pause(0.5)
        default: for _ in 0..<4 { tone(0.09, 2_000); pause(0.05) }; pause(0.35)
        }
        return WaveFile.data(samples, rate: Int(rate))
    }

    private enum Output {
        private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
        private static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: T) -> T? {
            var address = address, value = initial, size = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
        }
        private static let system = AudioObjectID(kAudioObjectSystemObject)

        static var current: AudioObjectID? { read(system, address(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)) }

        static var speakers: AudioObjectID? {
            var list = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return nil }
            var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
            guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &devices) == noErr else { return nil }
            return devices.first { device in
                guard read(device, address(kAudioDevicePropertyTransportType), UInt32(0)) == kAudioDeviceTransportTypeBuiltIn else { return false }
                return read(device, address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput), UInt32(0)) == 0x6973_706B // 'ispk'
                    || uid(device) == "BuiltInSpeakerDevice"
            }
        }

        static func uid(_ device: AudioObjectID) -> String? {
            var address = address(kAudioDevicePropertyDeviceUID), size = UInt32(MemoryLayout<CFString?>.size), value: Unmanaged<CFString>?
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
            return value?.takeRetainedValue() as String?
        }

        private static let volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        private static let muteAddress = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        static func volume(_ device: AudioObjectID) -> Float? { read(device, volumeAddress, Float32(0)) }
        static func muted(_ device: AudioObjectID) -> UInt32 { read(device, muteAddress, UInt32(0)) ?? 0 }
        static func set(_ device: AudioObjectID, volume: Float, muted: UInt32) {
            var address = volumeAddress, volume = Float32(volume), mute = muteAddress, muted = muted
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)
            AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted)
        }
        /// Volume of the Mac's speakers, for checks.
        static var report: String { speakers.map { "\(uid($0) ?? "?") volume \(volume($0) ?? -1) muted \(muted($0))" } ?? "no speakers" }
    }

    public static var speakerReport: String { Output.report }
}

enum WaveFile {
    static func data(_ samples: [Float], rate: Int) -> Data {
        var data = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        data.append(Data("RIFF".utf8)); u32(36 + bytes); data.append(Data("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        data.append(Data("data".utf8)); u32(bytes)
        samples.map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
