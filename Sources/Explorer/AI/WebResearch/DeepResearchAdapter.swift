import Foundation

/// agentic-research-engine：`research` → `deep_research`。
final class DeepResearchAdapter: AIToolAdapter, @unchecked Sendable {
    let id = "deep-research"

    private let web: WebResearchStore
    private var mcpClient: MinimalMCPStdioClient?
    /// 同时仅允许一个 Deep 调用。
    private var inFlight = false

    init(web: WebResearchStore) {
        self.web = web
    }

    func supportedTools() -> Set<AIToolName> {
        [.deepResearch]
    }

    func invoke(name: AIToolName, arguments: [String: Any]) async throws -> AIToolResult {
        guard name == .deepResearch else {
            return .failure(L10n.AI.WebResearch.noAdapter)
        }
        let snapshot = await MainActor.run { (
            backend: web.runtime.deepBackend,
            runtime: web.runtime
        ) }
        switch snapshot.backend {
        case .none:
            return .failure(L10n.AI.WebResearch.deepBackendMissing)
        case .agenticResearchMCP:
            return try await invokeViaMCP(arguments: arguments, runtime: snapshot.runtime)
        case .agenticResearchHTTP:
            return try await invokeViaHTTP(arguments: arguments, runtime: snapshot.runtime)
        }
    }

    func resetMemory() async -> String {
        let snapshot = await MainActor.run { web.runtime }
        switch snapshot.deepBackend {
        case .none:
            return L10n.AI.WebResearch.deepBackendMissing
        case .agenticResearchMCP:
            do {
                let client = try await ensureMCPClient(runtime: snapshot)
                let text = try await client.callTool(name: "reset_memory", arguments: [:])
                return text.isEmpty ? L10n.Settings.AI.WebResearch.resetMemoryDone : text
            } catch {
                return error.localizedDescription
            }
        case .agenticResearchHTTP:
            do {
                let base = snapshot.deepBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = URL(string: base)?.appendingPathComponent("reset_memory") else {
                    return L10n.Settings.AI.WebResearch.doctorBadURL
                }
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 30
                let (_, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (200..<300).contains(code)
                    ? L10n.Settings.AI.WebResearch.resetMemoryDone
                    : "HTTP \(code)"
            } catch {
                return error.localizedDescription
            }
        }
    }

    private func invokeViaMCP(
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult {
        if inFlight {
            return .failure(L10n.AI.WebResearch.deepBusy)
        }
        inFlight = true
        defer { inFlight = false }
        try Task.checkCancellation()

        let question = (arguments["question"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !question.isEmpty else {
            return .failure(L10n.AI.WebResearch.invalidArgs)
        }
        var params: [String: Any] = [
            "question": question,
            "memory": "off",
        ]
        if let domain = arguments["domain"] as? String,
           !domain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            params["domain"] = domain
        }

        let client = try await ensureMCPClient(runtime: runtime)
        await MainActor.run { WebResearchRuntimeHub.register(client) }
        let text = try await client.callTool(name: "research", arguments: params)
        return Self.parseResearchPayload(text, maxChars: runtime.maxFetchChars)
    }

    private func invokeViaHTTP(
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult {
        if inFlight {
            return .failure(L10n.AI.WebResearch.deepBusy)
        }
        inFlight = true
        defer { inFlight = false }
        try Task.checkCancellation()

        let question = (arguments["question"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !question.isEmpty else {
            return .failure(L10n.AI.WebResearch.invalidArgs)
        }
        let base = runtime.deepBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = URL(string: base) else {
            return .failure(L10n.Settings.AI.WebResearch.doctorBadURL)
        }
        var body: [String: Any] = ["question": question, "memory": "off"]
        if let domain = arguments["domain"] as? String, !domain.isEmpty {
            body["domain"] = domain
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("research"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = TimeInterval(runtime.deepTimeoutSeconds)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(code)"
            return .failure(String(msg.prefix(400)))
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        return Self.parseResearchPayload(text, maxChars: runtime.maxFetchChars)
    }

    private func ensureMCPClient(runtime: WebSearchRuntimeConfig) async throws -> MinimalMCPStdioClient {
        if let existing = mcpClient {
            return existing
        }
        let created = MinimalMCPStdioClient(config: .init(
            executable: runtime.resolvedDeepExecutable(),
            arguments: runtime.resolvedDeepArguments(),
            timeoutSeconds: TimeInterval(runtime.deepTimeoutSeconds),
            environment: TinySearchRuntimeSupport.processEnvironment(runtime: runtime)
        ))
        mcpClient = created
        return created
    }

    /// 解析 MCP/HTTP 返回的 JSON 或文本。
    static func parseResearchPayload(_ text: String, maxChars: Int) -> AIToolResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return packet(from: obj, fallbackRaw: trimmed, maxChars: maxChars)
        }
        // 尝试从混合文本中截取 JSON 对象
        if let start = trimmed.firstIndex(of: "{"),
           let end = trimmed.lastIndex(of: "}"),
           start < end {
            let slice = String(trimmed[start...end])
            if let data = slice.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return packet(from: obj, fallbackRaw: trimmed, maxChars: maxChars)
            }
        }
        let truncated = AIToolResultTruncator.truncate(trimmed, maxChars: maxChars)
        return .success(sources: [], snippets: [], rawForModel: truncated)
    }

    private static func packet(
        from obj: [String: Any],
        fallbackRaw: String,
        maxChars: Int
    ) -> AIToolResult {
        let answer = stringValue(obj["answer"])
            ?? stringValue(obj["summary"])
            ?? ""
        let verified = stringArray(obj["verified_claims"] ?? obj["verifiedClaims"])
        let unverified = stringArray(obj["unverified_claims"] ?? obj["unverifiedClaims"])
        let sources = parseSources(obj["sources"])
        let trace: String?
        if let t = obj["trace"] {
            if let s = t as? String {
                trace = s
            } else if let data = try? JSONSerialization.data(withJSONObject: t, options: [.prettyPrinted]),
                      let s = String(data: data, encoding: .utf8) {
                trace = s
            } else {
                trace = nil
            }
        } else {
            trace = nil
        }

        let packet = DeepResearchPacket(
            answer: answer,
            verifiedClaims: verified,
            unverifiedClaims: unverified,
            sources: sources,
            trace: trace
        )

        var lines: [String] = []
        lines.append("## Deep research answer")
        lines.append(answer.isEmpty ? "(empty)" : answer)
        if !verified.isEmpty {
            lines.append("\n## Verified claims (evidence-consistent, not ground truth)")
            for (i, c) in verified.enumerated() {
                lines.append("\(i + 1). \(c)")
            }
        }
        if !unverified.isEmpty {
            lines.append("\n## Unverified claims")
            for (i, c) in unverified.enumerated() {
                lines.append("\(i + 1). \(c)")
            }
        }
        if !sources.isEmpty {
            lines.append("\n## Sources")
            for (i, s) in sources.enumerated() {
                lines.append("\(i + 1). \(s.title) — \(s.url)")
            }
        }
        lines.append("\nNote: \(packet.verificationNote)")
        let raw = AIToolResultTruncator.truncate(lines.joined(separator: "\n"), maxChars: maxChars)
        return .success(
            sources: sources,
            snippets: verified.prefix(3).map { String($0.prefix(200)) },
            rawForModel: raw.isEmpty ? AIToolResultTruncator.truncate(fallbackRaw, maxChars: maxChars) : raw,
            deepPacket: packet
        )
    }

    private static func stringValue(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        return nil
    }

    private static func stringArray(_ any: Any?) -> [String] {
        if let arr = any as? [String] { return arr }
        if let arr = any as? [Any] {
            return arr.compactMap { item -> String? in
                if let s = item as? String { return s }
                if let dict = item as? [String: Any] {
                    return stringValue(dict["text"]) ?? stringValue(dict["claim"]) ?? stringValue(dict["content"])
                }
                return nil
            }
        }
        return []
    }

    private static func parseSources(_ any: Any?) -> [AIToolSource] {
        guard let arr = any as? [Any] else { return [] }
        var out: [AIToolSource] = []
        for item in arr {
            if let s = item as? String, case .success(let url) = AIToolURLPolicy.validatePublicHTTPURL(s) {
                out.append(AIToolSource(title: url.host ?? s, url: url.absoluteString, snippet: ""))
                continue
            }
            guard let dict = item as? [String: Any] else { continue }
            let urlString = stringValue(dict["url"]) ?? stringValue(dict["link"]) ?? ""
            guard case .success(let url) = AIToolURLPolicy.validatePublicHTTPURL(urlString) else { continue }
            let title = stringValue(dict["title"]) ?? stringValue(dict["name"]) ?? (url.host ?? urlString)
            let snippet = stringValue(dict["snippet"]) ?? stringValue(dict["summary"]) ?? ""
            out.append(AIToolSource(title: title, url: url.absoluteString, snippet: snippet))
        }
        return out
    }
}
