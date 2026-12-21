import Foundation

/// 股价/行情快路径：直连国内行情接口（通常 <300ms），绕过 DDGS + Playwright。
enum StockQuoteFastPath {
    struct ResolvedQuote: Sendable {
        var symbol: String
        var gtimgCode: String
        var url: String
        var displayName: String
        var price: String
        var prevClose: String
        var changePercent: String?
        var rawLine: String
    }

    /// 从 `web_search` / 自然语言里解析出可直连的行情代码。
    static func resolveGtimgCode(fromQuery query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        let lower = q.lowercased()

        // 常见别名（中英）
        let aliases: [(String, String)] = [
            ("特斯拉", "usTSLA"), ("tesla", "usTSLA"), ("tsla", "usTSLA"),
            ("英伟达", "usNVDA"), ("nvidia", "usNVDA"), ("nvda", "usNVDA"),
            ("苹果", "usAAPL"), ("aapl", "usAAPL"),
            ("微软", "usMSFT"), ("msft", "usMSFT"),
            ("谷歌", "usGOOGL"), ("googl", "usGOOGL"), ("goog", "usGOOG"),
            ("亚马逊", "usAMZN"), ("amzn", "usAMZN"),
            ("meta", "usMETA"), ("facebook", "usMETA"),
            ("台积电", "usTSM"), ("tsm", "usTSM"),
            ("招商银行", "sh600036"), ("贵州茅台", "sh600519"), ("茅台", "sh600519"),
            ("常山北明", "sz000158"), ("宁德时代", "sz300750"),
            ("比亚迪", "sz002594"), ("中国平安", "sh601318"),
            ("腾讯", "hk00700"), ("阿里", "hk09988"), ("美团", "hk03690"),
        ]
        for (key, code) in aliases where lower.contains(key.lowercased()) || q.contains(key) {
            return code
        }

        // A 股 6 位代码
        if let match = q.range(of: #"\b([036]\d{5})\b"#, options: .regularExpression) {
            let code = String(q[match])
            if code.hasPrefix("6") { return "sh\(code)" }
            return "sz\(code)"
        }

        // 港股 5 位（可选前导 hk）
        if let match = q.range(of: #"\b(?:hk)?(\d{4,5})\b"#, options: [.regularExpression, .caseInsensitive]) {
            let digits = String(q[match]).lowercased().replacingOccurrences(of: "hk", with: "")
            if digits.count == 4 || digits.count == 5 {
                return "hk" + String(repeating: "0", count: max(0, 5 - digits.count)) + digits
            }
        }

        // 美股 ticker：查询含「股/价/行情/stock/price」时才认 1–5 位大写字母，降低误伤
        let looksLikeQuote = lower.contains("股") || lower.contains("价") || lower.contains("行情")
            || lower.contains("stock") || lower.contains("price") || lower.contains("quote")
        if looksLikeQuote,
           let match = q.range(of: #"\b([A-Za-z]{1,5})\b"#, options: .regularExpression) {
            let ticker = String(q[match]).uppercased()
            let blocked: Set<String> = [
                "HTTP", "HTTPS", "URL", "HTML", "JSON", "AND", "THE", "FOR", "USD",
                "XAU", "XAG", "GOLD", "SPOT",
            ]
            if !blocked.contains(ticker) {
                return "us\(ticker)"
            }
        }
        return nil
    }

    static func quoteURL(forGtimgCode code: String) -> String {
        // 必须用 https：App Transport Security 会拦截明文 http，导致快路径整段失败。
        "https://qt.gtimg.cn/q=\(code)"
    }

    /// 将可能的 http 行情 URL 升为 https，避免 ATS。
    static func upgradedHTTPSIfNeeded(_ urlString: String) -> String {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(),
              isFastHTTPHost(host) else {
            return urlString
        }
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.scheme = "https"
        return comps?.string ?? urlString.replacingOccurrences(of: "http://", with: "https://")
    }

    static func isFastHTTPHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "qt.gtimg.cn"
            || h.hasSuffix(".gtimg.cn")
            || h == "hq.sinajs.cn"
            || h.hasSuffix(".sinajs.cn")
            || h == "push2.eastmoney.com"
            || h == "push2delay.eastmoney.com"
    }

    static func fetchQuote(
        gtimgCode: String,
        runtime: WebSearchRuntimeConfig = .default
    ) async throws -> ResolvedQuote {
        let urlString = quoteURL(forGtimgCode: gtimgCode)
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        let (data, http) = try await WebResearchHTTPClient.get(
            url: url,
            runtime: runtime,
            timeout: 6,
            headers: ["Referer": "https://finance.qq.com"]
        )
        guard (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let text = decodeGBKOrUTF8(data).trimmingCharacters(in: .whitespacesAndNewlines)
        return try parseGtimgLine(text, gtimgCode: gtimgCode, url: urlString)
    }

    static func fetchDirectHTTP(
        url: URL,
        runtime: WebSearchRuntimeConfig = .default
    ) async throws -> (body: String, title: String) {
        var headers: [String: String] = [:]
        if let host = url.host?.lowercased(), host.contains("sina") || host.contains("gtimg") {
            headers["Referer"] = "https://finance.sina.com.cn"
        }
        let (data, http) = try await WebResearchHTTPClient.get(
            url: url,
            runtime: runtime,
            timeout: 8,
            headers: headers
        )
        guard (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let body = decodeGBKOrUTF8(data)
        return (body, url.host ?? url.absoluteString)
    }

    static func searchResult(from quote: ResolvedQuote) -> AIToolResult {
        let snippet = summaryLine(quote)
        let source = AIToolSource(
            title: quote.displayName.isEmpty ? quote.symbol : quote.displayName,
            url: quote.url,
            snippet: snippet
        )
        let raw = """
        <search_results>
        [1] \(source.title) 实时行情（快路径）
        URL: \(quote.url)
        \(snippet)
        Raw: \(quote.rawLine)
        </search_results>
        """
        return .success(sources: [source], snippets: [snippet], rawForModel: raw)
    }

    static func fetchResult(from quote: ResolvedQuote, maxChars: Int) -> AIToolResult {
        let snippet = summaryLine(quote)
        let source = AIToolSource(
            title: quote.displayName.isEmpty ? quote.symbol : quote.displayName,
            url: quote.url,
            snippet: snippet
        )
        let body = """
        \(snippet)

        Raw quote line:
        \(quote.rawLine)
        """
        return AIToolResultTruncator.normalizeFetch(
            sources: [source],
            body: body,
            maxChars: maxChars
        )
    }

    // MARK: - Parse

    private static func parseGtimgLine(_ text: String, gtimgCode: String, url: String) throws -> ResolvedQuote {
        // v_usTSLA="200~name~TSLA.OQ~price~prev~open~..."
        guard let start = text.firstIndex(of: "\""),
              let end = text.lastIndex(of: "\""),
              start < end else {
            throw URLError(.cannotParseResponse)
        }
        let inner = String(text[text.index(after: start)..<end])
        let parts = inner.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 4 else { throw URLError(.cannotParseResponse) }
        let name = parts[1]
        let symbol = parts.count > 2 ? parts[2] : gtimgCode
        let price = parts[3]
        let prev = parts[4]
        var changePercent: String?
        if let p = Double(price), let c = Double(prev), c != 0 {
            let pct = (p - c) / c * 100
            changePercent = String(format: "%.2f%%", pct)
        }
        return ResolvedQuote(
            symbol: symbol,
            gtimgCode: gtimgCode,
            url: url,
            displayName: name,
            price: price,
            prevClose: prev,
            changePercent: changePercent,
            rawLine: text
        )
    }

    private static func summaryLine(_ quote: ResolvedQuote) -> String {
        var parts = [
            "代码 \(quote.symbol)",
            "现价 \(quote.price)",
            "昨收 \(quote.prevClose)",
        ]
        if let pct = quote.changePercent {
            parts.append("涨跌幅 \(pct)")
        }
        return parts.joined(separator: " · ")
    }

    private static func decodeGBKOrUTF8(_ data: Data) -> String {
        let gbk = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        let nsEnc = CFStringConvertEncodingToNSStringEncoding(gbk)
        if let s = String(data: data, encoding: String.Encoding(rawValue: nsEnc)) {
            return s
        }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }
}
