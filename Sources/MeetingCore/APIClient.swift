import Foundation

/// Talks to any server with an OpenAI-style `/chat/completions`, such as a local proxy. No tools are ever offered to the model.
struct APIClient {
    func ask(_ prompt: String, instructions: String, config: Config, schema: [String: Any]? = nil,
             timeout: Double, onDelta: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let model = config.apiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw AppError("Chưa điền model của API.") }
        var request = URLRequest(url: try Self.endpoint(config.apiBaseURL))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }

        var system = instructions
        // Many servers cannot enforce a schema, so it is also spelled out.
        if let schema {
            let text = String(decoding: try JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]), as: UTF8.self)
            system += "\nChỉ trả về đúng một đối tượng JSON theo JSON Schema sau, đủ mọi trường, không kèm chữ nào khác:\n" + text
        }
        var body: [String: Any] = ["model": model, "stream": true,
                                   "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]]
        if schema != nil { body["response_format"] = ["type": "json_object"] }
        body.merge(try Self.extra(config.apiExtra)) { _, own in own }

        let first = body, base = request
        let text = try await Self.within(timeout) {
            do { return try await Self.send(base, first, onDelta) } catch let error as Rejected where first["response_format"] != nil {
                var plain = first
                plain["response_format"] = nil
                do { return try await Self.send(base, plain, onDelta) } catch is Rejected { throw error }
            }
        }
        guard let schema else { return text }
        return Self.completed(text, schema: schema)
    }

    /// A 400 or 422, which some servers give for a parameter they do not know.
    private struct Rejected: LocalizedError {
        let errorDescription: String?
    }

    private static func within(_ seconds: Double, _ work: @escaping @Sendable () async throws -> String) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
                throw AppError("API không trả lời trong \(Int(seconds)) giây.")
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private static func send(_ request: URLRequest, _ body: [String: Any], _ onDelta: (@Sendable (String) -> Void)?) async throws -> String {
        var request = request
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var streamed = "", other = "", isStream = false
        for try await line in bytes.lines {
            guard status == 200, line.hasPrefix("data:") else { other += line + "\n"; continue }
            isStream = true
            let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if data == "[DONE]" { break }
            let message = object(data)
            if let error = message?["error"] { throw AppError("API: \(describe(error))") }
            let delta = (message?["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
            guard let piece = delta?["content"] as? String, !piece.isEmpty else { continue }
            streamed += piece
            onDelta?(withoutThinking(streamed))
        }
        if status != 200 {
            let reason = object(other)?["error"].map(describe) ?? String(other.prefix(200))
            let message = "API trả lỗi \(status): \(reason.trimmingCharacters(in: .whitespacesAndNewlines))"
            if status == 400 || status == 422 { throw Rejected(errorDescription: message) }
            throw AppError(message)
        }
        // Some servers ignore `stream` and answer in one piece.
        if !isStream {
            let message = (object(other)?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
            streamed = message?["content"] as? String ?? ""
        }
        let text = withoutThinking(streamed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AppError("API không trả về câu trả lời nào.") }
        return text
    }

    private static func object(_ text: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    private static func describe(_ error: Any) -> String {
        (error as? [String: Any])?["message"] as? String ?? "\(error)"
    }

    static func endpoint(_ base: String) throws -> URL {
        var text = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        if !text.hasSuffix("/chat/completions") { text += "/chat/completions" }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme), url.host != nil else {
            throw AppError("Base URL của API chưa đúng. Ví dụ: http://127.0.0.1:8080/v1")
        }
        return url
    }

    /// Server-specific request fields the user typed, such as one that turns thinking off.
    static func extra(_ text: String) throws -> [String: Any] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
        guard let fields = object(text) else { throw AppError("Tham số thêm của API phải là một đối tượng JSON.") }
        return fields
    }

    /// Some models put their reasoning in the answer itself.
    static func withoutThinking(_ text: String) -> String {
        if let end = text.range(of: "</think>", options: .backwards) { return String(text[end.upperBound...]) }
        return text.drop(while: \.isWhitespace).hasPrefix("<think>") ? "" : text
    }

    /// Takes the object out of code fences or chatter, and fills in text and list fields the model left out.
    /// The verdict and other choices are never made up.
    static func completed(_ text: String, schema: [String: Any]) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return text }
        let json = String(text[start...end])
        guard var answer = object(json), let properties = schema["properties"] as? [String: [String: Any]] else { return json }
        for (name, rule) in properties where answer[name] == nil || answer[name] is NSNull {
            if rule["type"] as? String == "string", rule["enum"] == nil { answer[name] = "" }
            if rule["type"] as? String == "array" { answer[name] = [Any]() }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: answer) else { return json }
        return String(decoding: data, as: UTF8.self)
    }
}
