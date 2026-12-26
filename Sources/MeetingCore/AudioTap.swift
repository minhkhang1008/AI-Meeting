import AVFoundation
import CoreAudio
import Foundation

public struct AudioProcess: Equatable {
    public let object: AudioObjectID
    public let pid: pid_t
    public let bundleID: String
    public let isPlaying: Bool

    public static func all() -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        return CA.array(system, kAudioHardwarePropertyProcessObjectList, AudioObjectID(0)).map {
            AudioProcess(object: $0,
                         pid: CA.value($0, kAudioProcessPropertyPID, pid_t(0)) ?? 0,
                         bundleID: CA.string($0, kAudioProcessPropertyBundleID) ?? "",
                         isPlaying: (CA.value($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0)
        }
    }
}

public protocol AudioSource: AnyObject {
    /// Delivers 16 kHz mono samples on a private queue.
    func start(_ onSamples: @escaping ([Float]) -> Void) throws
    /// Follows processes that appear or disappear. Called every couple of seconds.
    func refresh() throws
    func setMuted(_ muted: Bool) throws
    func stop()
}

/// Copies the sound of selected processes with a Core Audio process tap. While muted, the tap still hears
/// everything but nothing reaches the speakers. The system removes the tap if this app quits or crashes.
public final class ProcessTap: AudioSource {
    private let select: (AudioProcess) -> Bool
    private var muted: Bool
    private var onSamples: (([Float]) -> Void)?
    private var tapped: [AudioObjectID] = []
    private var session: TapSession?
    private let queue = DispatchQueue(label: "process-tap", qos: .userInitiated)
    private var liveSession = 0 // Only touched on `queue`.
    private var lastSession = 0

    public init(muted: Bool, select: @escaping (AudioProcess) -> Bool) {
        self.muted = muted
        self.select = select
    }

    public func start(_ onSamples: @escaping ([Float]) -> Void) throws {
        self.onSamples = onSamples
        try refresh()
    }

    public func refresh() throws {
        guard onSamples != nil else { return }
        let wanted = AudioProcess.all().filter(select).map(\.object).sorted()
        if wanted != tapped { try replaceSession(with: wanted) }
    }

    public func setMuted(_ muted: Bool) throws {
        let previous = self.muted
        self.muted = muted
        do { try replaceSession(with: tapped) } catch {
            self.muted = previous
            throw error
        }
    }

    public func stop() {
        onSamples = nil
        session = nil
        tapped = []
    }

    /// Core Audio refuses to change the mute state of a running tap, so a new tap takes over from the old one.
    /// The old one keeps delivering until the new one has sound, so no words are lost when the user is called.
    private func replaceSession(with objects: [AudioObjectID]) throws {
        guard let onSamples, !objects.isEmpty else {
            session = nil
            tapped = objects
            return
        }
        lastSession += 1
        let number = lastSession
        let old = session
        session = try TapSession(objects: objects, muted: muted, queue: queue) { [weak self] samples in
            guard let self, number >= self.liveSession else { return }
            if number > self.liveSession { self.liveSession = number }
            onSamples(samples)
        }
        tapped = objects
        if old != nil { queue.asyncAfter(deadline: .now() + 0.5) { _ = old } }
    }
}

private final class TapSession {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?

    init(objects: [AudioObjectID], muted: Bool, queue: DispatchQueue, onSamples: @escaping ([Float]) -> Void) throws {
        let description = CATapDescription(monoMixdownOfProcesses: objects)
        description.uuid = UUID()
        description.name = "AI Meeting"
        description.isPrivate = true
        description.muteBehavior = muted ? .muted : .unmuted
        try CA.check(AudioHardwareCreateProcessTap(description, &tap), "nghe tiếng Zoom")

        var format = AudioStreamBasicDescription()
        var address = CA.address(kAudioTapPropertyFormat)
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try CA.check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format), "đọc định dạng âm thanh")
        guard let input = AVAudioFormat(streamDescription: &format),
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Segmenter.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { throw AppError("Định dạng âm thanh không hỗ trợ.") }

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AI Meeting",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        try CA.check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device), "tạo thiết bị thu ảo")

        try CA.check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, queue) { _, data, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: input, bufferListNoCopy: data), buffer.frameLength > 0 else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * output.sampleRate / input.sampleRate) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var given = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            if converted.frameLength > 0, let samples = converted.floatChannelData?[0] {
                onSamples(Array(UnsafeBufferPointer(start: samples, count: Int(converted.frameLength))))
            }
        }, "đọc âm thanh")
        try CA.check(AudioDeviceStart(device, ioProc), "bắt đầu thu")
    }

    deinit {
        if device != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(device, ioProc)
                AudioDeviceDestroyIOProcID(device, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
    }
}

/// Plays a file into the pipeline at real speed, for testing without Zoom.
public final class FileSource: AudioSource {
    public let samples: [Float]
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "file-source")
    public let seconds: Double

    public init(url: URL) throws {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard file.fileFormat.sampleRate == Segmenter.sampleRate, file.fileFormat.channelCount == 1,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw AppError("Cần file WAV mono 16 kHz.")
        }
        try file.read(into: buffer)
        samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        seconds = Double(samples.count) / Segmenter.sampleRate
    }

    public func start(_ onSamples: @escaping ([Float]) -> Void) throws {
        let began = Date()
        var sent = 0
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.05)
        timer.setEventHandler { [samples, weak self] in
            let due = min(samples.count, Int(Date().timeIntervalSince(began) * Segmenter.sampleRate))
            if due > sent { onSamples(Array(samples[sent..<due])); sent = due }
            if sent == samples.count { self?.timer?.cancel() }
        }
        self.timer = timer
        timer.resume()
    }

    public func refresh() {}
    public func setMuted(_ muted: Bool) {}
    public func stop() { timer?.cancel() }
}

private enum CA {
    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func check(_ status: OSStatus, _ action: String) throws {
        guard status != noErr else { return }
        throw AppError("Không thể \(action) (mã lỗi \(status)). Kiểm tra quyền thu âm thanh hệ thống trong Cài đặt hệ thống.")
    }

    static func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        var address = address(selector), value = initial, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func array<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> [T] {
        var address = address(selector), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var values = [T](repeating: initial, count: Int(size) / MemoryLayout<T>.stride)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &values) == noErr else { return [] }
        return Array(values.prefix(Int(size) / MemoryLayout<T>.stride))
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector), size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
