import Foundation

/// open-websearch MCP（npx）：国内百度等引擎，无 API Key。
///
/// 前提：本机已装 Node.js（`npx` 在 PATH，常见 `/opt/homebrew/bin/npx`）。
/// 首次调用会经 `npx -y open-websearch@latest` 拉包并起 stdio MCP，冷启动可能较慢。
final class OpenWebSearchAdapter: @unchecked Sendable {
    /// open-websearch 冷启动（npx 拉包 + initialize）常超过默认 light 超时，单独抬高下限。
    private static let minimumMCPTimeoutSeconds: TimeInterval = 45

    private var mcpClient: MinimalMCPStdioClient?
    private var fingerprint: String?
    private var prewarmTask: Task<Void, Never>?

    var isAvailable: Bool {
        Self.resolveNpxPath() != nil
    }

    func invalidate() {
        prewarmTask?.cancel()
        prewarmTask = nil
        let client = mcpClient
        mcpClient = nil
        fingerprint = nil
        guard let client else { return }
        Task { await client.shutdown() }
    }

    /// 后台预热 MCP 会话，避免用户第一次提问撞上 npx 冷启动超时。
    func prewarmIfNeeded(runtime: WebSearchRuntimeConfig) {
        guard isAvailable else { return }
        prewarmTask?.cancel()
        prewarmTask = Task {
            do {
                let client = try await ensureClient(runtime: runtime)
                try await client.warmup()
            } catch {
                // 预热失败不抛；真正搜索时再报错
            }
        }
    }

    func search(query: String, maxResults: Int, runtime: WebSearchRuntimeConfig) async throws -> AIToolResult {
        let client = try await ensureClient(runtime: runtime)
        let engines = runtime.openWebSearchEngines
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var args: [String: Any] = [
            "query": query,
            "limit": max(1, min(maxResults, 10)),
        ]
        if !engines.isEmpty {
            // MCP schema 要求 engines 为 string 数组（非逗号串）
            args["engines"] = Array(engines)
        }
        let text = try await client.callTool(name: "search", arguments: args)
        return Self.parseSearchJSON(text, maxResults: maxResults, query: query)
    }

    func fetch(url: String, maxChars: Int, runtime: WebSearchRuntimeConfig) async throws -> AIToolResult {
        let client = try await ensureClient(runtime: runtime)
        let text = try await client.callTool(
            name: "fetchWebContent",
            arguments: ["url": url]
        )
        return AIToolResultTruncator.normalizeFetch(
            sources: [
                AIToolSource(
                    title: URL(string: url)?.host ?? url,
                    url: url,
                    snippet: String(text.prefix(200))
                ),
            ],
            body: text,
            maxChars: maxChars
        )
    }

    // MARK: - MCP

    private func ensureClient(runtime: WebSearchRuntimeConfig) async throws -> MinimalMCPStdioClient {
        let timeout = max(TimeInterval(runtime.lightTimeoutSeconds), Self.minimumMCPTimeoutSeconds)
        let fp = "open-websearch|\(Int(timeout))|\(runtime.openWebSearchEngines)"
        if let existing = mcpClient, fingerprint == fp {
            return existing
        }
        if let old = mcpClient {
            await old.shutdown()
        }
        guard let npx = Self.resolveNpxPath() else {
            throw MinimalMCPStdioClient.ClientError.executableNotFound("npx")
        }
        let created = MinimalMCPStdioClient(config: .init(
            executable: npx,
            arguments: ["-y", "open-websearch@latest"],
            timeoutSeconds: timeout,
            environment: Self.processEnvironment(runtime: runtime)
        ))
        mcpClient = created
        fingerprint = fp
        await MainActor.run { WebResearchRuntimeHub.register(created) }
        return created
    }

    static func resolveNpxPath() -> String? {
        WebResearchRuntimeDoctor.resolveExecutablePath("npx")
    }

    private static func processEnvironment(runtime: WebSearchRuntimeConfig) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let path = env["PATH"] ?? ""
        let extras = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        env["PATH"] = path.isEmpty ? extras : "\(extras):\(path)"
        env["DEFAULT_SEARCH_ENGINE"] = runtime.openWebSearchEngines
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? "baidu"
        if let proxy = runtime.resolvedProxyURLString() {
            env["USE_PROXY"] = "true"
            env["PROXY_URL"] = proxy
            env["HTTP_PROXY"] = proxy
            env["HTTPS_PROXY"] = proxy
        }
        return env
    }

    /// 解析 open-websearch MCP `search` 文本。
    /// 现行包返回 `{ query, results: [...] }`；旧版/部分引擎可能直接返回数组。
    static func parseSearchJSON(
        _ text: String,
        maxResults: Int,
        query: String
    ) -> AIToolResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = extractResultItems(from: trimmed)
        guard !items.isEmpty else {
            // 非 JSON：仍可能有可用文本
            if trimmed.count > 40, !trimmed.lowercased().contains("error") {
                return AIToolResultTruncator.normalizeSearch(
                    sources: [
                        AIToolSource(title: "open-websearch", url: "https://github.com/Aas-ee/open-webSearch", snippet: String(trimmed.prefix(200))),
                    ],
                    maxResults: maxResults
                )
            }
            return .failure("open-websearch empty for: \(query)")
        }

        var sources: [AIToolSource] = []
        var lines: [String] = ["<search_results>"]
        for (idx, item) in items.enumerated() {
            if sources.count >= max(1, maxResults) { break }
            let title = (item["title"] as? String) ?? "Result \(idx + 1)"
            let url = (item["url"] as? String) ?? ""
            let desc = (item["description"] as? String)
                ?? (item["snippet"] as? String)
                ?? ""
            let engine = (item["engine"] as? String) ?? ""
            guard !url.isEmpty || !desc.isEmpty else { continue }
            let snippetParts = [engine.isEmpty ? nil : engine, desc.isEmpty ? nil : desc]
                .compactMap { $0 }
            let snippet = snippetParts.joined(separator: " · ")
            // 百度常无 description：用标题兜底，避免证据判定因无 snippet 行而整段作废
            let evidenceLine = snippet.isEmpty ? title : snippet
            let source = AIToolSource(
                title: title,
                url: url.isEmpty ? "https://open-web-search.local/#\(idx)" : url,
                snippet: String((snippet.isEmpty ? title : snippet).prefix(280))
            )
            sources.append(source)
            lines.append("[\(sources.count)] \(title)")
            if !url.isEmpty { lines.append("URL: \(url)") }
            if !evidenceLine.isEmpty { lines.append(evidenceLine) }
            lines.append("")
        }
        lines.append("</search_results>")
        lines.append("Source: open-websearch (query=\(query))")
        guard !sources.isEmpty else {
            return .failure("open-websearch empty for: \(query)")
        }
        return .success(
            sources: sources,
            snippets: sources.map(\.snippet),
            rawForModel: lines.joined(separator: "\n")
        )
    }

    private static func extractResultItems(from text: String) -> [[String: Any]] {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            // 夹杂 markdown：优先截取含 results 的对象，再退回数组
            if let objStart = text.firstIndex(of: "{"),
               let objEnd = text.lastIndex(of: "}"),
               objStart < objEnd {
                let slice = String(text[objStart...objEnd])
                if let d = slice.data(using: .utf8),
                   let nested = try? JSONSerialization.jsonObject(with: d) {
                    return items(fromJSON: nested)
                }
            }
            if let start = text.firstIndex(of: "["),
               let end = text.lastIndex(of: "]"),
               start < end {
                let slice = String(text[start...end])
                if let d = slice.data(using: .utf8),
                   let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
                    return arr
                }
            }
            return []
        }
        return items(fromJSON: obj)
    }

    private static func items(fromJSON obj: Any) -> [[String: Any]] {
        if let arr = obj as? [[String: Any]] {
            return arr
        }
        if let dict = obj as? [String: Any] {
            if let results = dict["results"] as? [[String: Any]] {
                return results
            }
            if let data = dict["data"] as? [String: Any],
               let results = data["results"] as? [[String: Any]] {
                return results
            }
        }
        return []
    }
}
