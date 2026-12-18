import Foundation

struct AIChatRequestMessage: Equatable, Sendable {
    var role: AIChatRole
    var content: String
    var images: [AIChatImagePayload] = []
}

enum AIChatServiceError: Error, LocalizedError, Equatable {
    case noProviderConfigured
    case missingAPIKey
    case invalidURL
    case httpStatus(Int, String)
    case emptyResponse
    case cancelled
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .noProviderConfigured: return L10n.AI.Chat.errorNoProvider
        case .missingAPIKey: return L10n.AI.Chat.errorMissingKey
        case .invalidURL: return L10n.AI.Chat.errorInvalidURL
        case .httpStatus(let code, let body):
            let snippet = body.isEmpty ? "" : " — " + String(body.prefix(160))
            return L10n.AI.Chat.errorHTTP(code) + snippet
        case .emptyResponse: return L10n.AI.Chat.errorEmptyResponse
        case .cancelled: return L10n.AI.Chat.errorCancelled
        case .decoding(let detail): return L10n.AI.Chat.errorDecoding(detail)
        }
    }
}

enum AIChatService {
    /// 流式补全；`onDelta` 可能在后台线程调用，调用方需自行切主线程更新 UI。
    /// 增量可能含 `content` 与/或 `reasoning`（推理模型思考过程）。
    static func streamCompletion(
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        messages: [AIChatRequestMessage],
        onDelta: @escaping @Sendable (AIStreamDelta) -> Void
    ) async throws {
        if provider.kind.requiresAPIKey {
            let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !key.isEmpty else { throw AIChatServiceError.missingAPIKey }
        }

        switch provider.kind {
        case .anthropic:
            try await streamAnthropic(
                provider: provider,
                model: model,
                apiKey: apiKey ?? "",
                messages: messages,
                onDelta: onDelta
            )
        case .ollama:
            try await streamOllama(
                provider: provider,
                model: model,
                messages: messages,
                onDelta: onDelta
            )
        default:
            try await streamOpenAICompatible(
                provider: provider,
                model: model,
                apiKey: apiKey,
                messages: messages,
                onDelta: onDelta
            )
        }
    }

    /// 一次性补全（内部仍走流式聚合）；用于 Skills 重排等短调用。
    static func completeOnce(
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        messages: [AIChatRequestMessage],
        timeoutSeconds: TimeInterval = 12
    ) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                let box = ContentBox()
                try await streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    messages: messages
                ) { delta in
                    if !delta.content.isEmpty {
                        box.append(delta.content)
                    }
                }
                let text = box.snapshot()
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AIChatServiceError.emptyResponse
                }
                return text
            }
            group.addTask {
                let nanos = UInt64(max(1, timeoutSeconds) * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanos)
                throw AIChatServiceError.cancelled
            }
            let first = try await group.next()!
            group.cancelAll()
            return first
        }
    }

    private final class ContentBox: @unchecked Sendable {
        private let lock = NSLock()
        private var text = ""

        func append(_ chunk: String) {
            lock.lock()
            text += chunk
            lock.unlock()
        }

        func snapshot() -> String {
            lock.lock()
            defer { lock.unlock() }
            return text
        }
    }

    // MARK: - OpenAI Compatible

    private static func streamOpenAICompatible(
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        messages: [AIChatRequestMessage],
        onDelta: @escaping @Sendable (AIStreamDelta) -> Void
    ) async throws {
        let base = trimmedBase(provider.baseURL)
        guard let url = URL(string: base + "/chat/completions") else {
            throw AIChatServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": model.modelID,
            "stream": true,
            "messages": messages.map { openAIMessageObject($0) },
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        try await streamSSE(request: request) { event in
            if let delta = AIOpenAIStreamParser.delta(fromSSEData: event), !delta.isEmpty {
                onDelta(delta)
            }
        }
    }

    // MARK: - Anthropic

    private static func streamAnthropic(
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String,
        messages: [AIChatRequestMessage],
        onDelta: @escaping @Sendable (AIStreamDelta) -> Void
    ) async throws {
        let base = trimmedBase(provider.baseURL)
        guard let url = URL(string: base + "/v1/messages") else {
            throw AIChatServiceError.invalidURL
        }

        var systemPrompt: String?
        var apiMessages: [[String: Any]] = []
        for message in messages {
            switch message.role {
            case .system:
                systemPrompt = (systemPrompt.map { $0 + "\n" } ?? "") + message.content
            case .user, .assistant:
                apiMessages.append([
                    "role": message.role.rawValue,
                    "content": message.content,
                ])
            case .localAction:
                // 防御：正常路径应已在 asRequestMessage 映射为 user。
                apiMessages.append([
                    "role": AIChatRole.user.rawValue,
                    "content": message.content,
                ])
            }
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        var body: [String: Any] = [
            "model": model.modelID,
            "max_tokens": 4096,
            "stream": true,
            "messages": apiMessages,
        ]
        if let systemPrompt, !systemPrompt.isEmpty {
            body["system"] = systemPrompt
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        try await streamSSE(request: request) { event in
            if let delta = AIAnthropicStreamParser.delta(fromSSEData: event), !delta.isEmpty {
                onDelta(delta)
            }
        }
    }

    // MARK: - Ollama native

    private static func streamOllama(
        provider: AIProviderConfig,
        model: AIModelConfig,
        messages: [AIChatRequestMessage],
        onDelta: @escaping @Sendable (AIStreamDelta) -> Void
    ) async throws {
        let base = trimmedBase(provider.baseURL)
        guard let url = URL(string: base + "/api/chat") else {
            throw AIChatServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": model.modelID,
            "stream": true,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        try await ensureHTTPSuccess(response: response, bytes: bytes)

        // 必须按 Data 累积再 UTF-8 解码；切勿 `UnicodeScalar(byte)`，否则中文等多字节字符会乱码。
        try await AIStreamByteLineReader.consume(bytes) { line in
            guard !line.isEmpty,
                  let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return }
            var delta = AIStreamDelta()
            if let message = json["message"] as? [String: Any] {
                if let content = message["content"] as? String {
                    delta.content = content
                }
                if let thinking = message["thinking"] as? String {
                    delta.reasoning = thinking
                } else if let reasoning = message["reasoning"] as? String {
                    delta.reasoning = reasoning
                }
            }
            if !delta.isEmpty {
                onDelta(delta)
            }
        }
    }

    // MARK: - SSE

    private static func streamSSE(
        request: URLRequest,
        onEvent: @escaping @Sendable (String) throws -> Void
    ) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        try await ensureHTTPSuccess(response: response, bytes: bytes)

        try await AIStreamByteLineReader.consume(bytes) { rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else { return }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload.isEmpty || payload == "[DONE]" { return }
            try onEvent(String(payload))
        }
    }

    private static func ensureHTTPSuccess(
        response: URLResponse,
        bytes: URLSession.AsyncBytes
    ) async throws {
        guard let http = response as? HTTPURLResponse else {
            throw AIChatServiceError.decoding("non-http")
        }
        guard !(200..<300).contains(http.statusCode) else { return }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > 4096 { break }
        }
        let body = String(data: data, encoding: .utf8) ?? ""
        throw AIChatServiceError.httpStatus(http.statusCode, body)
    }

    private static func trimmedBase(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func openAIMessageObject(_ message: AIChatRequestMessage) -> [String: Any] {
        if message.images.isEmpty {
            return ["role": message.role.rawValue, "content": message.content]
        }
        var content: [[String: Any]] = [
            ["type": "text", "text": message.content],
        ]
        for image in message.images {
            content.append([
                "type": "image_url",
                "image_url": [
                    "url": "data:\(image.mimeType);base64,\(image.base64)",
                ],
            ])
        }
        return ["role": message.role.rawValue, "content": content]
    }
}

/// 按字节读流、以 `\n` 切行并用 UTF-8 解码（`0x0A` 不会出现在 UTF-8 多字节序列中，切行安全）。
enum AIStreamByteLineReader {
    static func consume(
        _ bytes: URLSession.AsyncBytes,
        onLine: (String) throws -> Void
    ) async throws {
        var buffer = Data()
        for try await byte in bytes {
            if Task.isCancelled { throw AIChatServiceError.cancelled }
            buffer.append(byte)
            try drainCompleteLines(from: &buffer, onLine: onLine)
        }
        if !buffer.isEmpty,
           let trailing = String(data: buffer, encoding: .utf8)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\r")) {
            let line = trailing.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty {
                try onLine(line)
            }
        }
    }

    /// 供单测：把原始字节缓冲切成 UTF-8 行。
    static func lines(from data: Data) -> [String] {
        var buffer = data
        var result: [String] = []
        try? drainCompleteLines(from: &buffer) { line in
            result.append(line)
        }
        if !buffer.isEmpty, let trailing = String(data: buffer, encoding: .utf8) {
            let line = trailing
                .trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if !line.isEmpty { result.append(line) }
        }
        return result
    }

    private static func drainCompleteLines(
        from buffer: inout Data,
        onLine: (String) throws -> Void
    ) throws {
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<newline)
            let next = buffer.index(after: newline)
            buffer.removeSubrange(buffer.startIndex..<next)
            guard let line = String(data: lineData, encoding: .utf8) else { continue }
            let normalized = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            try onLine(normalized)
        }
    }
}

enum AIOpenAIStreamParser {
    static func delta(fromSSEData payload: String) -> AIStreamDelta? {
        guard payload != "[DONE]",
              let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first
        else { return nil }

        var result = AIStreamDelta()
        if let delta = first["delta"] as? [String: Any] {
            if let content = delta["content"] as? String {
                result.content = content
            }
            if let reasoning = delta["reasoning_content"] as? String {
                result.reasoning = reasoning
            } else if let reasoning = delta["reasoning"] as? String {
                result.reasoning = reasoning
            }
        } else if let message = first["message"] as? [String: Any] {
            if let content = message["content"] as? String {
                result.content = content
            }
            if let reasoning = message["reasoning_content"] as? String {
                result.reasoning = reasoning
            } else if let reasoning = message["reasoning"] as? String {
                result.reasoning = reasoning
            }
        }
        return result.isEmpty ? nil : result
    }

    /// 兼容旧测试：仅取正文增量。
    static func contentDelta(fromSSEData payload: String) -> String? {
        let content = delta(fromSSEData: payload)?.content ?? ""
        return content.isEmpty ? nil : content
    }
}

enum AIAnthropicStreamParser {
    static func delta(fromSSEData payload: String) -> AIStreamDelta? {
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String,
              type == "content_block_delta",
              let delta = json["delta"] as? [String: Any]
        else { return nil }

        var result = AIStreamDelta()
        if let text = delta["text"] as? String {
            result.content = text
        }
        if let thinking = delta["thinking"] as? String {
            result.reasoning = thinking
        }
        return result.isEmpty ? nil : result
    }

    static func textDelta(fromSSEData payload: String) -> String? {
        let content = delta(fromSSEData: payload)?.content ?? ""
        return content.isEmpty ? nil : content
    }
}
