import Foundation

/// 贵金属等商品快路径（新浪/腾讯期货串）。
enum CommodityQuoteFastPath {
    struct Quote: Sendable {
        var code: String
        var label: String
        var price: String
        var prevClose: String?
        var url: String
        var raw: String
    }

    /// 是否像在问现货黄金 / XAU。
    static func isGoldQuery(_ query: String) -> Bool {
        let q = query.lowercased()
        let keys = [
            "现货黄金", "黄金价格", "黄金价", "金价", "伦敦金", "国际金价",
            "xau", "xauusd", "spot gold", "gold price", "黄金行情",
        ]
        return keys.contains { q.contains($0) || query.contains($0) }
    }

    static func resolveGoldCode(fromQuery query: String) -> String? {
        guard isGoldQuery(query) else { return nil }
        let q = query.lowercased()
        if q.contains("白银") || q.contains("silver") || q.contains("xag") {
            return nil
        }
        // COMEX 黄金期货串；伦敦现货优先 hf_XAU
        if q.contains("comex") || q.contains("期货") {
            return "hf_GC"
        }
        return "hf_XAU"
    }

    static func fetchGoldQuote(
        code: String = "hf_XAU",
        runtime: WebSearchRuntimeConfig = .default
    ) async throws -> Quote {
        // 优先腾讯；失败再新浪
        if let quote = try? await fetchGtimgCommodity(code: code, runtime: runtime), !quote.price.isEmpty {
            return quote
        }
        return try await fetchSinaCommodity(code: code, runtime: runtime)
    }

    static func searchResult(from quote: Quote) -> AIToolResult {
        let snippet = "\(quote.label) (\(quote.code)): \(quote.price)"
            + (quote.prevClose.map { " · 昨结/参考 \($0)" } ?? "")
        let source = AIToolSource(title: quote.label, url: quote.url, snippet: snippet)
        let raw = """
        <search_results>
        [1] \(quote.label) 实时行情（商品快路径）
        URL: \(quote.url)
        \(snippet)
        Raw: \(quote.raw)
        </search_results>
        """
        return .success(sources: [source], snippets: [snippet], rawForModel: raw)
    }

    // MARK: - Sources

    private static func fetchGtimgCommodity(
        code: String,
        runtime: WebSearchRuntimeConfig
    ) async throws -> Quote {
        let urlString = "https://qt.gtimg.cn/q=\(code)"
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        let (data, http) = try await WebResearchHTTPClient.get(
            url: url,
            runtime: runtime,
            timeout: 6,
            headers: ["Referer": "https://finance.qq.com"]
        )
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        let text = decodeGBKOrUTF8(data).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("pv_none_match") { throw URLError(.cannotParseResponse) }
        return try parseGtimgOrSina(text, code: code, url: urlString, label: label(for: code))
    }

    private static func fetchSinaCommodity(
        code: String,
        runtime: WebSearchRuntimeConfig
    ) async throws -> Quote {
        let urlString = "https://hq.sinajs.cn/list=\(code)"
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        let (data, http) = try await WebResearchHTTPClient.get(
            url: url,
            runtime: runtime,
            timeout: 6,
            headers: ["Referer": "https://finance.sina.com.cn"]
        )
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        let text = decodeGBKOrUTF8(data).trimmingCharacters(in: .whitespacesAndNewlines)
        return try parseGtimgOrSina(text, code: code, url: urlString, label: label(for: code))
    }

    /// gtimg: `v_hf_XAU="price,..."；sina: `var hq_str_hf_XAU="price,..."`.
    private static func parseGtimgOrSina(
        _ text: String,
        code: String,
        url: String,
        label: String
    ) throws -> Quote {
        guard let start = text.firstIndex(of: "\""),
              let end = text.lastIndex(of: "\""),
              start < end else {
            throw URLError(.cannotParseResponse)
        }
        let inner = String(text[text.index(after: start)..<end])
        guard !inner.isEmpty else { throw URLError(.cannotParseResponse) }
        let parts = inner.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        // 腾讯/新浪期货串：第 1 字段多为最新价，第 8 字段参考昨结
        let price = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !price.isEmpty, Double(price) != nil else {
            throw URLError(.cannotParseResponse)
        }
        let prev: String? = {
            guard parts.count > 7 else { return nil }
            let p = parts[7].trimmingCharacters(in: .whitespacesAndNewlines)
            return p.isEmpty ? nil : p
        }()
        return Quote(
            code: code,
            label: label,
            price: price,
            prevClose: prev,
            url: url,
            raw: text
        )
    }

    private static func label(for code: String) -> String {
        switch code {
        case "hf_XAU": return "现货黄金 XAU"
        case "hf_GC": return "COMEX 黄金"
        default: return code
        }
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
