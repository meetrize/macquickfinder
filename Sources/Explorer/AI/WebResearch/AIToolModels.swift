import Foundation

/// 稳定工具名（对模型暴露；与后端实现解耦）。
enum AIToolName: String, CaseIterable, Sendable {
    case webSearch = "web_search"
    case webFetch = "web_fetch"
    case deepResearch = "deep_research"
}

struct AIToolDefinition: Equatable {
    var name: AIToolName
    var description: String
    /// 简化 JSON Schema（object properties）；完整 OpenAI tools 由 Registry 组装。
    var parameterSchema: [String: Any]
    var timeoutSeconds: Int
    /// 是否要求联网开关 / Doctor 通过。
    var requiresWebResearch: Bool

    static func == (lhs: AIToolDefinition, rhs: AIToolDefinition) -> Bool {
        lhs.name == rhs.name
            && lhs.description == rhs.description
            && lhs.timeoutSeconds == rhs.timeoutSeconds
            && lhs.requiresWebResearch == rhs.requiresWebResearch
    }
}

struct AIToolSource: Equatable, Identifiable, Codable, Sendable {
    var id: String
    var title: String
    var url: String
    var snippet: String

    init(id: String = UUID().uuidString, title: String, url: String, snippet: String) {
        self.id = id
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

struct AIToolResult: Equatable, Sendable {
    var ok: Bool
    var sources: [AIToolSource]
    var snippets: [String]
    /// 回灌给模型的正文（已截断）。
    var rawForModel: String
    var errorMessage: String?
    /// 仅 `deep_research` 填充。
    var deepPacket: DeepResearchPacket?
    /// 级联检索路径（供 UI 展示）。
    var pathTrace: WebResearchPathTrace?

    static func failure(_ message: String, pathTrace: WebResearchPathTrace? = nil) -> AIToolResult {
        AIToolResult(
            ok: false,
            sources: [],
            snippets: [],
            rawForModel: "Error: \(message)",
            errorMessage: message,
            deepPacket: nil,
            pathTrace: pathTrace
        )
    }

    static func success(
        sources: [AIToolSource],
        snippets: [String],
        rawForModel: String,
        deepPacket: DeepResearchPacket? = nil,
        pathTrace: WebResearchPathTrace? = nil
    ) -> AIToolResult {
        AIToolResult(
            ok: true,
            sources: sources,
            snippets: snippets,
            rawForModel: rawForModel,
            errorMessage: nil,
            deepPacket: deepPacket,
            pathTrace: pathTrace
        )
    }
}

protocol AIToolAdapter: AnyObject {
    var id: String { get }
    func supportedTools() -> Set<AIToolName>
    func invoke(name: AIToolName, arguments: [String: Any]) async throws -> AIToolResult
}

enum AIToolURLPolicy {
    enum Rejection: Error, Equatable {
        case message(String)

        var localizedDescription: String {
            switch self {
            case .message(let text): return text
            }
        }
    }

    /// 仅允许公网 http(s)；拒绝 file、私网与 link-local。
    static func validatePublicHTTPURL(_ string: String) -> Result<URL, Rejection> {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            return .failure(.message(L10n.AI.WebResearch.invalidURL))
        }
        guard scheme == "http" || scheme == "https" else {
            return .failure(.message(L10n.AI.WebResearch.onlyHTTP))
        }
        guard let host = url.host, !host.isEmpty else {
            return .failure(.message(L10n.AI.WebResearch.invalidURL))
        }
        if isPrivateOrLocalHost(host) {
            return .failure(.message(L10n.AI.WebResearch.privateHostBlocked))
        }
        return .success(url)
    }

    static func isPrivateOrLocalHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower.hasSuffix(".localhost") || lower == "0.0.0.0" {
            return true
        }
        if lower.hasPrefix("[") {
            // 简化：拒绝显式 IPv6 字面量中的链路本地/唯一本地前缀常见形态
            if lower.hasPrefix("[::1]") || lower.hasPrefix("[fe80:") || lower.hasPrefix("[fc") || lower.hasPrefix("[fd") {
                return true
            }
        }
        let parts = lower.split(separator: ".").compactMap { UInt8(String($0)) }
        if parts.count == 4 {
            let a = parts[0], b = parts[1]
            if a == 10 { return true }
            if a == 127 { return true }
            if a == 0 { return true }
            if a == 169 && b == 254 { return true }
            if a == 172 && (16...31).contains(b) { return true }
            if a == 192 && b == 168 { return true }
        }
        return false
    }
}

enum AIToolResultTruncator {
    static func truncate(_ text: String, maxChars: Int) -> String {
        guard maxChars > 0, text.count > maxChars else { return text }
        let idx = text.index(text.startIndex, offsetBy: maxChars)
        return String(text[..<idx]) + "\n…[truncated]"
    }

    static func normalizeSearch(
        sources: [AIToolSource],
        maxResults: Int,
        maxSnippetChars: Int = 500
    ) -> AIToolResult {
        let capped = Array(sources.prefix(max(0, maxResults)))
        let snippets = capped.map { AIToolResultTruncator.truncate($0.snippet, maxChars: maxSnippetChars) }
        var lines: [String] = ["<search_results>"]
        for (i, s) in capped.enumerated() {
            lines.append("[\(i + 1)] \(s.title)")
            lines.append("URL: \(s.url)")
            if !s.snippet.isEmpty {
                lines.append(AIToolResultTruncator.truncate(s.snippet, maxChars: maxSnippetChars))
            }
            lines.append("")
        }
        lines.append("</search_results>")
        return .success(sources: capped, snippets: snippets, rawForModel: lines.joined(separator: "\n"))
    }

    static func normalizeFetch(
        sources: [AIToolSource],
        body: String,
        maxChars: Int
    ) -> AIToolResult {
        let truncated = truncate(body, maxChars: maxChars)
        let header = sources.first.map { "URL: \($0.url)\nTitle: \($0.title)\n\n" } ?? ""
        return .success(
            sources: sources,
            snippets: [truncate(body, maxChars: min(400, maxChars))],
            rawForModel: header + truncated
        )
    }
}
