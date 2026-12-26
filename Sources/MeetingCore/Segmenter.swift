import Foundation

public struct AudioSegment {
    public var samples: [Float]
    public var start: Date
    public var seconds: Double { Double(samples.count) / Segmenter.sampleRate }
}

/// Cuts 16 kHz mono audio into phrases at pauses. Not thread safe: call it from one queue.
public final class Segmenter: @unchecked Sendable {
    public static let sampleRate = 16_000.0
    private let frame = 480 // 30 ms
    private let hangFrames: Int // silence that ends a phrase
    private let preRollFrames = 10
    private let minSpeechFrames: Int
    private let quietestSpeech: Float
    private let maxFrames: Int // bounds how late a name can be noticed
    private let splitSearchFrames = 80

    private var pending: [Float] = []
    private var preRoll: [[Float]] = []
    private var frames: [[Float]] = []
    private var levels: [Float] = []
    private var speechFrames = 0
    private var silentRun = 0
    private var noise: Float = 0.0008
    private var lastInput = Date.distantPast
    private let onSegment: (AudioSegment) -> Void

    public init(config: Config = Config(), onSegment: @escaping (AudioSegment) -> Void) {
        func frames(_ seconds: Double) -> Int { Int((seconds / 0.03).rounded()) }
        hangFrames = max(3, frames(config.pauseSeconds))
        minSpeechFrames = max(1, frames(config.minSpeechSeconds))
        maxFrames = max(100, frames(config.maxPhraseSeconds))
        quietestSpeech = Float(config.quietestSpeech)
        self.onSegment = onSegment
    }

    public func push(_ samples: [Float], now: Date = Date()) {
        lastInput = now
        pending += samples
        var offset = 0
        while pending.count - offset >= frame {
            process(Array(pending[offset..<(offset + frame)]), now: now)
            offset += frame
        }
        pending.removeFirst(offset)
    }

    /// The tap stops calling back when Zoom stops rendering, so a trailing phrase needs a timer to close it.
    public func closeIfIdle(now: Date = Date()) {
        if !frames.isEmpty, now.timeIntervalSince(lastInput) > 0.6 { emit(count: frames.count, now: now) }
    }

    public func flush(now: Date = Date()) { if !frames.isEmpty { emit(count: frames.count, now: now) } }

    private func process(_ f: [Float], now: Date) {
        let level = (f.reduce(0) { $0 + $1 * $1 } / Float(f.count)).squareRoot()
        let isSpeech = level > max(quietestSpeech, min(noise * 3.5, 0.02))
        noise += (level - noise) * (isSpeech ? 0.0005 : 0.05)

        if frames.isEmpty {
            preRoll.append(f)
            if preRoll.count > preRollFrames { preRoll.removeFirst() }
            guard isSpeech else { return }
            frames = preRoll
            levels = Array(repeating: 1, count: preRoll.count)
            preRoll = []
            speechFrames = 1
            silentRun = 0
            return
        }
        frames.append(f)
        levels.append(level)
        if isSpeech { speechFrames += 1; silentRun = 0 } else { silentRun += 1 }

        if silentRun >= hangFrames {
            emit(count: frames.count, now: now)
        } else if frames.count >= maxFrames {
            // Split at the quietest recent moment rather than in the middle of a word.
            let from = levels.count - splitSearchFrames
            let cut = levels[from...].enumerated().min { $0.element < $1.element }!.offset + from + 1
            emit(count: cut, now: now)
        }
    }

    private func emit(count: Int, now: Date) {
        let secondsBuffered = Double(frames.count * frame) / Self.sampleRate
        let enough = speechFrames >= minSpeechFrames
        let segment = AudioSegment(samples: Array(frames[..<count].joined()), start: now.addingTimeInterval(-secondsBuffered))
        frames.removeFirst(count)
        levels.removeFirst(count)
        // What is left after a forced split is the start of the next phrase.
        speechFrames = frames.isEmpty ? 0 : max(minSpeechFrames, frames.count)
        silentRun = 0
        if enough { onSegment(segment) }
    }
}
