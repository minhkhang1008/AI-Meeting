import CSherpaOnnx
import Foundation

/// Turns Vietnamese speech into text on this Mac with the Gipformer model. The model stays in memory only during a meeting.
/// In tests on real Vietnamese recordings it made about half the errors of Whisper large-v3-turbo and ran 30 times faster.
public final class SpeechRecognizer: @unchecked Sendable {
    // Everything that touches the model runs here, so stopping waits for a phrase in progress.
    private let queue = DispatchQueue(label: "speech-recognizer", qos: .userInitiated)
    private var handle: OpaquePointer?
    private var names: [String] = []

    public init() {}

    public func start(names: [String]) async throws {
        let files = ["encoder.onnx", "decoder.onnx", "joiner.onnx", "tokens.txt"].map { Config.modelURL.appendingPathComponent($0).path }
        guard files.allSatisfy(FileManager.default.fileExists) else {
            throw AppError("Chưa có model nhận giọng nói trong ứng dụng hoặc thư mục hỗ trợ.")
        }
        try await onQueue { [self] in
            self.names = names
            guard handle == nil else { return }
            // The library copies these strings while creating the recognizer.
            let c = (files + ["cpu", "greedy_search"]).map { strdup($0) }
            defer { c.forEach { free($0) } }
            func p(_ i: Int) -> UnsafePointer<CChar>? { c[i].map { UnsafePointer($0) } }
            var config = SherpaOnnxOfflineRecognizerConfig()
            config.feat_config.sample_rate = Int32(Segmenter.sampleRate)
            config.feat_config.feature_dim = 80
            config.model_config.transducer.encoder = p(0)
            config.model_config.transducer.decoder = p(1)
            config.model_config.transducer.joiner = p(2)
            config.model_config.tokens = p(3)
            config.model_config.num_threads = 2
            config.model_config.provider = p(4)
            config.decoding_method = p(5)
            handle = SherpaOnnxCreateOfflineRecognizer(&config)
            if handle == nil { throw AppError("Không mở được model nhận giọng nói. Hãy chạy lại scripts/setup.sh.") }
        }
    }

    public func stop() {
        queue.async { [self] in
            if let handle { SherpaOnnxDestroyOfflineRecognizer(handle) }
            handle = nil
        }
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        try await onQueue { [self] in
            guard let handle, let stream = SherpaOnnxCreateOfflineStream(handle) else { throw AppError("Bộ nhận giọng nói chưa chạy.") }
            defer { SherpaOnnxDestroyOfflineStream(stream) }
            SherpaOnnxAcceptWaveformOffline(stream, Int32(Segmenter.sampleRate), samples, Int32(samples.count))
            SherpaOnnxDecodeOfflineStream(handle, stream)
            guard let result = SherpaOnnxGetOfflineStreamResult(stream) else { throw AppError("Không đọc được kết quả nhận giọng nói.") }
            defer { SherpaOnnxDestroyOfflineRecognizerResult(result) }
            return Self.tidy(result.pointee.text.map { String(cString: $0) } ?? "", names: names)
        }
    }

    private func onQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result(catching: work)) } }
    }

    /// The model writes capitals only and no punctuation. Make that readable and keep the user's name capitalized.
    public static func tidy(_ raw: String, names: [String]) -> String {
        var text = raw.precomposedStringWithCanonicalMapping.lowercased()
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard text.rangeOfCharacter(from: .alphanumerics) != nil else { return "" }
        for name in names.sorted(by: { $0.count < $1.count }) where !name.isEmpty {
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: name.precomposedStringWithCanonicalMapping.lowercased()) + "(?![\\p{L}\\p{N}])"
            text = text.replacingOccurrences(of: pattern, with: NSRegularExpression.escapedTemplate(for: name), options: [.regularExpression, .caseInsensitive])
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

public struct TranscriptLine: Identifiable, Equatable {
    public let id = UUID()
    public let time: Date
    public let text: String
}

/// Transcribes phrases in order. When recognition falls behind, waiting phrases are joined into one request.
actor Transcriber {
    private let recognizer: SpeechRecognizer
    private var queue: [AudioSegment] = []
    private var worker: Task<Void, Never>?
    private let onLine: @Sendable (TranscriptLine) async -> Void
    private let onError: @Sendable (String) async -> Void

    init(recognizer: SpeechRecognizer, onLine: @escaping @Sendable (TranscriptLine) async -> Void, onError: @escaping @Sendable (String) async -> Void) {
        self.recognizer = recognizer
        self.onLine = onLine
        self.onError = onError
    }

    func add(_ segment: AudioSegment) {
        queue.append(segment)
        if worker == nil { worker = Task { await run() } }
    }

    func drain() async { while let w = worker { await w.value } }

    private func run() async {
        while !queue.isEmpty {
            var job = queue.removeFirst()
            while let next = queue.first, job.seconds + next.seconds < 25 {
                job.samples += [Float](repeating: 0, count: 4_800) + next.samples
                queue.removeFirst()
            }
            do {
                let text = try await recognizer.transcribe(job.samples)
                if !text.isEmpty { await onLine(TranscriptLine(time: job.start, text: text)) }
            } catch {
                await onError("Mất một đoạn \(Int(job.seconds)) giây do lỗi nhận giọng nói: \(error.localizedDescription)")
            }
        }
        worker = nil
    }
}
