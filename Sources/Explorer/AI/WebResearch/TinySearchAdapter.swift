import Foundation

/// TinySearch Light 后端：`search` / `scrape_urls` → `web_search` / `web_fetch`。
final class TinySearchAdapter: AIToolAdapter, @unchecked Sendable {
    let id = "tinysearch"

    private let web: WebResearchStore
    private var mcpClient: MinimalMCPStdioClient?
    private var mcpFingerprint: String?

    init(web: WebResearchStore) {
        self.web = web
    }

    func supportedTools() -> Set<AIToolName> {
        [.webSearch, .webFetch]
    }

    /// 设置变更后丢弃旧 MCP 进程，使下次调用带上新代理/配置。
    func invalidateMCPSession() {
        let client = mcpClient
        mcpClient = nil
        mcpFingerprint = nil
        guard let client else { return }
        Task { await client.shutdown() }
    }

    func invoke(name: AIToolName, arguments: [String: Any]) async throws -> AIToolResult {
        let snapshot = await MainActor.run { (
            backend: web.runtime.lightBackend,
            runtime: web.runtime
        ) }
        switch snapshot.backend {
        case .none:
            return .failure(L10n.AI.WebResearch.noAdapter)
        case .tinysearchMCP, .tinysearchHTTP:
            if let fast = try await tryFastPath(name: name, arguments: arguments, runtime: snapshot.runtime) {
                return fast
            }
            return try await invokeBackendOnly(name: name, arguments: arguments)
        }
    }

    /// 跳过快路径，仅走 MCP/HTTP（供级联末级调用）。
    func invokeBackendOnly(name: AIToolName, arguments: [String: Any]) async throws -> AIToolResult {
        let snapshot = await MainActor.run { (
            backend: web.runtime.lightBackend,
            runtime: web.runtime
        ) }
        switch snapshot.backend {
        case .none:
            return .failure(L10n.AI.WebResearch.noAdapter)
        case .tinysearchMCP:
            return try await invokeViaMCP(name: name, arguments: arguments, runtime: snapshot.runtime)
        case .tinysearchHTTP:
            return try await invokeViaHTTP(name: name, arguments: arguments, runtime: snapshot.runtime)
        }
    }

    func tryFastPathPublic(
        name: AIToolName,
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult? {
        try await tryFastPath(name: name, arguments: arguments, runtime: runtime)
    }

    static func parseSearchItemsPublic(_ arguments: [String: Any]) throws -> [[String: Any]] {
        try parseSearchItems(arguments)
    }

    static func parseFetchItemsPublic(_ arguments: [String: Any], maxURLs: Int) throws -> [[String: Any]] {
        try parseFetchItems(arguments, maxURLs: maxURLs)
    }

    /// 仅对 `web_fetch` 的已知轻量 host 直连 HTTP（非查询猜测）。
    private func tryFastPath(
        name: AIToolName,
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult? {
        let normalized = MeoFindToolsParser.normalizeArguments(tool: name, args: arguments)
        switch name {
        case .webSearch:
            // 搜索侧不再做行情关键词抢跑；统一走级联（元宝优先）。
            return nil
        case .webFetch:
            let items = try Self.parseFetchItems(normalized, maxURLs: runtime.maxFetchURLs)
            guard let rawURL = items.first?["url"] as? String else { return nil }
            let urlString = StockQuoteFastPath.upgradedHTTPSIfNeeded(rawURL)
            guard let url = URL(string: urlString),
                  let host = url.host else {
                return nil
            }
            // 官方美债曲线 XML
            if host.lowercased().contains("treasury.gov"),
               url.path.lowercased().contains("yield.xml") {
                if let result = try? await MarketDataFastPath.fetchTreasuryYields(runtime: runtime),
                   result.ok {
                    return result
                }
            }
            // Yahoo chart：美债等指数
            if host.contains("yahoo.com"), url.path.contains("/chart/") {
                if let data = try? await fetchYahooChartAsToolResult(url: url, runtime: runtime) {
                    return data
                }
            }
            // qt.gtimg.cn/q=usTSLA
            if host.lowercased().contains("gtimg.cn"),
               let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let q = comps.queryItems?.first(where: { $0.name == "q" })?.value,
               !q.isEmpty {
                do {
                    let quote = try await StockQuoteFastPath.fetchQuote(gtimgCode: q, runtime: runtime)
                    return StockQuoteFastPath.fetchResult(from: quote, maxChars: runtime.maxFetchChars)
                } catch {
                    return nil
                }
            }
            guard StockQuoteFastPath.isFastHTTPHost(host) else { return nil }
            do {
                let fetched = try await StockQuoteFastPath.fetchDirectHTTP(url: url, runtime: runtime)
                return AIToolResultTruncator.normalizeFetch(
                    sources: [
                        AIToolSource(
                            title: fetched.title,
                            url: url.absoluteString,
                            snippet: String(fetched.body.prefix(200))
                        ),
                    ],
                    body: fetched.body,
                    maxChars: min(runtime.maxFetchChars, 4_000)
                )
            } catch {
                return nil
            }
        case .deepResearch:
            return nil
        }
    }

    private func fetchYahooChartAsToolResult(
        url: URL,
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult? {
        let (data, http) = try await WebResearchHTTPClient.get(
            url: url,
            runtime: runtime,
            timeout: 10,
            headers: ["Accept": "application/json"]
        )
        guard (200..<300).contains(http.statusCode),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chart = obj["chart"] as? [String: Any],
              let results = chart["result"] as? [[String: Any]],
              let first = results.first,
              let meta = first["meta"] as? [String: Any] else {
            return nil
        }
        let symbol = (meta["symbol"] as? String) ?? url.lastPathComponent
        let price = meta["regularMarketPrice"]
        let prev = meta["chartPreviousClose"] ?? meta["previousClose"]
        let body = """
        Yahoo chart meta for \(symbol):
        regularMarketPrice=\(String(describing: price))
        previousClose=\(String(describing: prev))
        raw=\(String(data: data, encoding: .utf8).map { String($0.prefix(800)) } ?? "")
        """
        return AIToolResultTruncator.normalizeFetch(
            sources: [
                AIToolSource(
                    title: symbol,
                    url: url.absoluteString,
                    snippet: String(body.prefix(200))
                ),
            ],
            body: body,
            maxChars: runtime.maxFetchChars
        )
    }

    /// 后台预热：只做 MCP initialize，避免首问冷启动 `uvx`。
    func prewarmMCPIfNeeded() {
        Task { [weak self] in
            guard let self else { return }
            let runtime = await MainActor.run { self.web.runtime }
            guard runtime.lightBackend == .tinysearchMCP else { return }
            do {
                let client = try await self.ensureMCPClient(runtime: runtime)
                try await client.warmup()
            } catch {
                // 预热失败不打扰用户。
            }
        }
    }

    private func ensureMCPClient(runtime: WebSearchRuntimeConfig) async throws -> MinimalMCPStdioClient {
        let fingerprint = runtime.lightProcessFingerprint
        if let existing = mcpClient, mcpFingerprint == fingerprint {
            return existing
        }
        if let old = mcpClient {
            await old.shutdown()
        }
        let created = MinimalMCPStdioClient(config: .init(
            executable: runtime.resolvedLightExecutable(),
            arguments: runtime.resolvedLightArguments(),
            timeoutSeconds: TimeInterval(runtime.lightTimeoutSeconds),
            environment: TinySearchRuntimeSupport.processEnvironment(runtime: runtime)
        ))
        mcpClient = created
        mcpFingerprint = fingerprint
        await MainActor.run { WebResearchRuntimeHub.register(created) }
        return created
    }

    private func invokeViaMCP(
        name: AIToolName,
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult {
        let client = try await ensureMCPClient(runtime: runtime)
        try Task.checkCancellation()

        let normalized = MeoFindToolsParser.normalizeArguments(tool: name, args: arguments)
        switch name {
        case .webSearch:
            let items = try Self.parseSearchItems(normalized)
            let text = try await client.callTool(
                name: "search",
                arguments: ["items": items]
            )
            return Self.parseSearchToolText(text, maxResults: runtime.maxSearchResults)
        case .webFetch:
            let items = try Self.parseFetchItems(normalized, maxURLs: runtime.maxFetchURLs)
            let text = try await client.callTool(
                name: "scrape_urls",
                arguments: ["items": items]
            )
            let url = (items.first?["url"] as? String) ?? ""
            return AIToolResultTruncator.normalizeFetch(
                sources: [
                    AIToolSource(title: URL(string: url)?.host ?? url, url: url, snippet: String(text.prefix(200))),
                ],
                body: text,
                maxChars: runtime.maxFetchChars
            )
        case .deepResearch:
            return .failure(L10n.AI.WebResearch.noAdapter)
        }
    }

    private func invokeViaHTTP(
        name: AIToolName,
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult {
        let base = runtime.lightBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = URL(string: base) else {
            return .failure(L10n.Settings.AI.WebResearch.doctorBadURL)
        }
        let normalized = MeoFindToolsParser.normalizeArguments(tool: name, args: arguments)
        let path: String
        let body: [String: Any]
        switch name {
        case .webSearch:
            path = "search"
            body = ["items": try Self.parseSearchItems(normalized)]
        case .webFetch:
            path = "scrape"
            body = ["items": try Self.parseFetchItems(normalized, maxURLs: runtime.maxFetchURLs)]
        case .deepResearch:
            return .failure(L10n.AI.WebResearch.noAdapter)
        }
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = TimeInterval(runtime.lightTimeoutSeconds)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(code)"
            return .failure(String(msg.prefix(400)))
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        if name == .webSearch {
            return Self.parseSearchToolText(text, maxResults: runtime.maxSearchResults)
        }
        let url = (try Self.parseFetchItems(normalized, maxURLs: runtime.maxFetchURLs).first?["url"] as? String) ?? ""
        return AIToolResultTruncator.normalizeFetch(
            sources: [AIToolSource(title: "fetch", url: url, snippet: String(text.prefix(200)))],
            body: text,
            maxChars: runtime.maxFetchChars
        )
    }

    static func parseSearchItems(_ arguments: [String: Any]) throws -> [[String: Any]] {
        if let items = arguments["items"] as? [[String: Any]], !items.isEmpty {
            return items.map { item in
                var out: [String: Any] = ["query": item["query"] as? String ?? ""]
                if let domains = item["domains"] as? [String] {
                    out["domains"] = domains
                }
                return out
            }
        }
        if let query = arguments["query"] as? String, !query.isEmpty {
            return [["query": query]]
        }
        throw NSError(
            domain: "TinySearchAdapter",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: L10n.AI.WebResearch.invalidArgs]
        )
    }

    static func parseFetchItems(_ arguments: [String: Any], maxURLs: Int) throws -> [[String: Any]] {
        guard let items = arguments["items"] as? [[String: Any]], !items.isEmpty else {
            throw NSError(
                domain: "TinySearchAdapter",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.AI.WebResearch.invalidArgs]
            )
        }
        var out: [[String: Any]] = []
        for item in items {
            guard let urlString = item["url"] as? String else { continue }
            switch AIToolURLPolicy.validatePublicHTTPURL(urlString) {
            case .failure(let rejection):
                throw NSError(
                    domain: "TinySearchAdapter",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: rejection.localizedDescription]
                )
            case .success(let url):
                var row: [String: Any] = ["url": url.absoluteString]
                if let q = item["query"] as? String, !q.isEmpty {
                    row["query"] = q
                }
                out.append(row)
            }
        }
        guard !out.isEmpty else {
            throw NSError(
                domain: "TinySearchAdapter",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.AI.WebResearch.invalidArgs]
            )
        }
        return Array(out.prefix(max(1, maxURLs)))
    }

    /// 从 TinySearch MCP 文本（常为 XML 块）抽出标题/URL/摘要。
    static func parseSearchToolText(_ text: String, maxResults: Int) -> AIToolResult {
        var sources: [AIToolSource] = []
        // 宽松解析：抓 URL: 行与邻近标题
        let lines = text.components(separatedBy: .newlines)
        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("url:") {
                let url = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                var title = URL(string: url)?.host ?? url
                var snippet = ""
                if i > 0 {
                    let prev = lines[i - 1].trimmingCharacters(in: .whitespaces)
                    if !prev.isEmpty, !prev.lowercased().hasPrefix("url:") {
                        title = prev.replacingOccurrences(
                            of: #"^\[\d+\]\s*"#,
                            with: "",
                            options: .regularExpression
                        )
                    }
                }
                if i + 1 < lines.count {
                    let next = lines[i + 1].trimmingCharacters(in: .whitespaces)
                    if !next.lowercased().hasPrefix("url:"), !next.hasPrefix("[") {
                        snippet = next
                    }
                }
                if case .success = AIToolURLPolicy.validatePublicHTTPURL(url) {
                    sources.append(AIToolSource(title: title, url: url, snippet: snippet))
                }
            }
            // Markdown / XML href
            if let match = line.range(of: #"https?://[^\s<>\"]+"#, options: .regularExpression) {
                let url = String(line[match])
                if case .success = AIToolURLPolicy.validatePublicHTTPURL(url),
                   !sources.contains(where: { $0.url == url }) {
                    sources.append(AIToolSource(title: URL(string: url)?.host ?? url, url: url, snippet: ""))
                }
            }
            i += 1
        }
        if sources.isEmpty {
            return .success(
                sources: [],
                snippets: [],
                rawForModel: AIToolResultTruncator.truncate(text, maxChars: 8_000)
            )
        }
        return AIToolResultTruncator.normalizeSearch(sources: sources, maxResults: maxResults)
    }
}
