import Foundation

/// Talks to one long-lived `codex app-server`, which avoids the start-up cost of `codex exec` on every question.
/// Each request gets its own throwaway thread, so an urgent answer never waits for a notes update.
public final class CodexClient: @unchecked Sendable {
    private final class Turn {
        var text = ""
        var deltas = ""
        var lastError: String?
        let onDelta: (@Sendable (String) -> Void)?
        var finish: ((Result<String, Error>) -> Void)?
        init(onDelta: (@Sendable (String) -> Void)?) { self.onDelta = onDelta }
    }

    private let queue = DispatchQueue(label: "codex-client")
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var nextID = 0
    private var replies: [Int: (Result<[String: Any], Error>) -> Void] = [:]
    private var turns: [String: Turn] = [:]
    private var starting: Task<Void, Error>?

    public init() {}

    // Meeting speech is untrusted text, so Codex gets no tools it could be talked into using.
    private static let disabled = ["apps", "plugins", "shell_tool", "unified_exec", "browser_use", "browser_use_external",
                                   "in_app_browser", "image_generation", "view_image"]

    public func ask(_ prompt: String, instructions: String, model: String, effort: String = "low", schema: [String: Any]? = nil,
                    timeout: Double, onDelta: (@Sendable (String) -> Void)? = nil) async throws -> String {
        try await ensureStarted()
        let thread = try await request("thread/start", [
            "model": model, "serviceTier": "priority", "cwd": Self.workFolder.path, "approvalPolicy": "never",
            "sandbox": "read-only", "ephemeral": true, "baseInstructions": instructions, "config": ["web_search": "disabled"],
        ], timeout: 20)
        guard let id = (thread["thread"] as? [String: Any])?["id"] as? String else { throw AppError("Codex không mở được phiên mới.") }
        defer { queue.async { self.send(["id": self.newID(), "method": "thread/unsubscribe", "params": ["threadId": id]]) } }

        var params: [String: Any] = ["threadId": id, "effort": effort, "input": [["type": "text", "text": prompt, "text_elements": []]]]
        if let schema { params["outputSchema"] = schema }
        let turnParams = params
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let turn = Turn(onDelta: onDelta)
                turn.finish = { [weak self] result in
                    guard let self, self.turns.removeValue(forKey: id) != nil else { return }
                    continuation.resume(with: result)
                }
                self.turns[id] = turn
                self.call("turn/start", turnParams) { if case .failure(let error) = $0 { turn.finish?(.failure(error)) } }
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    turn.finish?(.failure(AppError("Codex không trả lời trong \(Int(timeout)) giây.")))
                }
            }
        }
    }

    public func stop() {
        queue.async {
            self.process?.terminate()
            self.shutDown("Codex đã dừng.")
        }
    }

    private static var workFolder: URL { Config.supportURL.appendingPathComponent("codex-empty") }

    private func ensureStarted() async throws {
        let task: Task<Void, Error> = queue.sync {
            if let starting { return starting } // Also while it is still launching; `shutDown` clears it when the process ends.
            let task = Task { try await self.launch() }
            starting = task
            return task
        }
        do { try await task.value } catch {
            queue.sync { if starting == task { starting = nil } }
            throw error
        }
    }

    private func launch() async throws {
        try FileManager.default.createDirectory(at: Self.workFolder, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try Tools.find("codex"))
        p.arguments = ["app-server"] + Self.disabled.flatMap { ["--disable", $0] }
        p.currentDirectoryURL = Self.workFolder
        p.environment = Tools.environment
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { self?.queue.async { self?.receive(data) } }
        }
        p.terminationHandler = { [weak self] ended in
            self?.queue.async { if self?.process === ended { self?.shutDown("Codex bị tắt đột ngột.") } }
        }
        try p.run()
        queue.sync {
            process = p
            input = stdin.fileHandleForWriting
            buffer = Data()
        }
        _ = try await request("initialize", ["clientInfo": ["name": "ai-meeting", "title": "AI Meeting", "version": "0.1"]], timeout: 20)
        queue.async { self.send(["method": "initialized"]) }
    }

    private func request(_ method: String, _ params: [String: Any], timeout: Double) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let id = self.call(method, params) { continuation.resume(with: $0) }
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    self.replies.removeValue(forKey: id)?(.failure(AppError("Codex không phản hồi (\(method)).")))
                }
            }
        }
    }

    // Everything below runs on `queue`.

    private func newID() -> Int { nextID += 1; return nextID }

    @discardableResult
    private func call(_ method: String, _ params: [String: Any], reply: @escaping (Result<[String: Any], Error>) -> Void) -> Int {
        let id = newID()
        replies[id] = reply
        send(["id": id, "method": method, "params": params])
        return id
    }

    private func send(_ message: [String: Any]) {
        guard let input, var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(0x0A)
        try? input.write(contentsOf: data)
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            if let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { handle(message) }
        }
    }

    private func handle(_ message: [String: Any]) {
        let params = message["params"] as? [String: Any] ?? [:]
        guard let method = message["method"] as? String else {
            guard let id = message["id"] as? Int, let reply = replies.removeValue(forKey: id) else { return }
            if let error = message["error"] as? [String: Any] {
                reply(.failure(AppError("Codex: \(error["message"] as? String ?? "lỗi không rõ")")))
            } else {
                reply(.success(message["result"] as? [String: Any] ?? [:]))
            }
            return
        }
        if let id = message["id"] { // The server is asking for an approval or a tool: always refuse.
            send(["id": id, "error": ["code": -32601, "message": "not supported"]])
            return
        }
        guard let threadID = params["threadId"] as? String, let turn = turns[threadID] else { return }
        switch method {
        case "item/agentMessage/delta":
            turn.deltas += params["delta"] as? String ?? ""
            turn.onDelta?(turn.deltas)
        case "item/started":
            if (params["item"] as? [String: Any])?["type"] as? String == "agentMessage" { turn.deltas = "" }
        case "item/completed":
            if let item = params["item"] as? [String: Any], item["type"] as? String == "agentMessage" {
                turn.text = item["text"] as? String ?? turn.text
            }
        case "error":
            turn.lastError = (params["error"] as? [String: Any])?["message"] as? String
        case "turn/completed":
            let info = params["turn"] as? [String: Any]
            if info?["status"] as? String == "completed", !turn.text.isEmpty {
                turn.finish?(.success(turn.text))
            } else {
                let reason = (info?["error"] as? [String: Any])?["message"] as? String ?? turn.lastError ?? "không có câu trả lời"
                turn.finish?(.failure(AppError("Codex: \(reason)")))
            }
        default: break
        }
    }

    private func shutDown(_ reason: String) {
        process = nil
        input = nil
        starting = nil
        let error = AppError(reason)
        let waiting = replies.values
        replies = [:]
        waiting.forEach { $0(.failure(error)) }
        turns.values.forEach { $0.finish?(.failure(error)) }
    }
}
