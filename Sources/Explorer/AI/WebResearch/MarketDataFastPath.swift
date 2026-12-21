import Foundation

/// 美债等宏观利率快路径：优先官方 Treasury yield.xml，失败再走 Yahoo chart。
enum MarketDataFastPath {
    struct YieldPoint: Sendable {
        var symbol: String
        var label: String
        var price: Double
        var prevClose: Double?
        var url: String
    }

    static let treasuryYieldXMLURL = URL(
        string: "https://home.treasury.gov/sites/default/files/interest-rates/yield.xml"
    )!

    /// 是否像在问美债/美债收益率。
    static func isTreasuryQuery(_ query: String) -> Bool {
        let q = query.lowercased()
        let keys = [
            "美债", "美债利息", "美债收益", "国债收益", "treasury", "us treasury",
            "bond yield", "ust yield", "dgs10", "dgs2", "dgs30", "^tnx", "tnx",
            "10年期美债", "二年期美债", "三十年期美债", "10y treasury", "10-year treasury",
            "yield curve", "国债利率",
        ]
        return keys.contains { q.contains($0) || query.contains($0) }
    }

    /// Yahoo 符号：短端/中段/10Y/30Y（官方 XML 失败时的兜底）。
    static let treasurySymbols: [(symbol: String, label: String)] = [
        ("^IRX", "13-week / short-term"),
        ("^FVX", "5-year"),
        ("^TNX", "10-year"),
        ("^TYX", "30-year"),
    ]

    static func fetchTreasuryYields(runtime: WebSearchRuntimeConfig) async throws -> AIToolResult {
        if let official = try? await fetchTreasuryGovXML(runtime: runtime), official.ok {
            return official
        }
        return try await fetchYahooTreasuryBundle(runtime: runtime)
    }

    // MARK: - Official Treasury.gov XML

    private static func fetchTreasuryGovXML(runtime: WebSearchRuntimeConfig) async throws -> AIToolResult {
        // 官方站通常直连即可；代理异常时再试无代理，避免美债查询被代理拖死。
        var data: Data
        var http: HTTPURLResponse
        do {
            let first = try await WebResearchHTTPClient.get(
                url: treasuryYieldXMLURL,
                runtime: runtime,
                timeout: 12,
                headers: ["Accept": "application/xml,text/xml,*/*"]
            )
            if !(200..<300).contains(first.1.statusCode) {
                throw URLError(.badServerResponse)
            }
            data = first.0
            http = first.1
        } catch {
            var direct = runtime
            direct.proxyEnabled = false
            let second = try await WebResearchHTTPClient.get(
                url: treasuryYieldXMLURL,
                runtime: direct,
                timeout: 12,
                headers: ["Accept": "application/xml,text/xml,*/*"]
            )
            data = second.0
            http = second.1
        }
        guard (200..<300).contains(http.statusCode),
              let xml = String(data: data, encoding: .utf8),
              !xml.isEmpty else {
            throw URLError(.badServerResponse)
        }
        guard let parsed = parseLatestTreasuryXML(xml) else {
            throw URLError(.cannotParseResponse)
        }

        var lines: [String] = [
            "<search_results>",
            "[1] US Treasury Daily Yield Curve (treasury.gov)",
            "URL: \(treasuryYieldXMLURL.absoluteString)",
            "As of \(parsed.date):",
        ]
        var sources: [AIToolSource] = []
        for point in parsed.points {
            let snippet = String(format: "%@: %.2f%%", point.label, point.price)
            lines.append(snippet)
            sources.append(
                AIToolSource(
                    title: "US \(point.label)",
                    url: treasuryYieldXMLURL.absoluteString,
                    snippet: "\(parsed.date) · \(snippet)"
                )
            )
        }
        lines.append("</search_results>")
        lines.append("Source: home.treasury.gov yield.xml (official Daily Treasury Par Yield Curve Rates)")

        return .success(
            sources: sources,
            snippets: sources.map(\.snippet),
            rawForModel: lines.joined(separator: "\n")
        )
    }

    private struct ParsedCurve {
        var date: String
        var points: [YieldPoint]
    }

    private static func parseLatestTreasuryXML(_ xml: String) -> ParsedCurve? {
        let blocks = xml.components(separatedBy: "<G_NEW_DATE>")
        guard blocks.count > 1 else { return nil }
        // 取最后一个完整日期块
        for block in blocks.reversed() {
            guard let date = firstXMLTag("BID_CURVE_DATE", in: block)
                ?? firstXMLTag("NEW_DATE", in: block) else { continue }
            let mapping: [(tag: String, label: String, symbol: String)] = [
                ("BC_3MONTH", "3-month", "DGS3MO"),
                ("BC_6MONTH", "6-month", "DGS6MO"),
                ("BC_1YEAR", "1-year", "DGS1"),
                ("BC_2YEAR", "2-year", "DGS2"),
                ("BC_5YEAR", "5-year", "DGS5"),
                ("BC_7YEAR", "7-year", "DGS7"),
                ("BC_10YEAR", "10-year", "DGS10"),
                ("BC_20YEAR", "20-year", "DGS20"),
                ("BC_30YEAR", "30-year", "DGS30"),
            ]
            var points: [YieldPoint] = []
            for item in mapping {
                guard let raw = firstXMLTag(item.tag, in: block),
                      let value = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                      value > 0 else { continue }
                points.append(
                    YieldPoint(
                        symbol: item.symbol,
                        label: item.label,
                        price: value,
                        prevClose: nil,
                        url: treasuryYieldXMLURL.absoluteString
                    )
                )
            }
            if !points.isEmpty {
                return ParsedCurve(date: date.trimmingCharacters(in: .whitespacesAndNewlines), points: points)
            }
        }
        return nil
    }

    private static func firstXMLTag(_ tag: String, in text: String) -> String? {
        guard let start = text.range(of: "<\(tag)>"),
              let end = text.range(of: "</\(tag)>", range: start.upperBound..<text.endIndex) else {
            return nil
        }
        return String(text[start.upperBound..<end.lowerBound])
    }

    // MARK: - Yahoo fallback

    private static func fetchYahooTreasuryBundle(runtime: WebSearchRuntimeConfig) async throws -> AIToolResult {
        var points: [YieldPoint] = []
        var errors: [String] = []

        await withTaskGroup(of: Result<YieldPoint, Error>.self) { group in
            for item in treasurySymbols {
                group.addTask {
                    do {
                        let point = try await fetchYahooIndex(
                            symbol: item.symbol,
                            label: item.label,
                            runtime: runtime
                        )
                        return .success(point)
                    } catch {
                        return .failure(error)
                    }
                }
            }
            for await result in group {
                switch result {
                case .success(let point):
                    points.append(point)
                case .failure(let error):
                    errors.append(error.localizedDescription)
                }
            }
        }

        points.sort { lhs, rhs in
            let order = ["^IRX", "^FVX", "^TNX", "^TYX"]
            return (order.firstIndex(of: lhs.symbol) ?? 99) < (order.firstIndex(of: rhs.symbol) ?? 99)
        }

        guard !points.isEmpty else {
            let msg = errors.isEmpty ? "no treasury data" : errors.joined(separator: "; ")
            return .failure(msg)
        }

        var lines: [String] = [
            "<search_results>",
            "[1] US Treasury yields (Yahoo Finance fallback)",
        ]
        var sources: [AIToolSource] = []
        for (i, p) in points.enumerated() {
            var change = ""
            if let prev = p.prevClose, prev != 0 {
                let pct = (p.price - prev) / prev * 100
                change = String(format: " · Δ %.2f%%", pct)
            }
            let snippet = String(format: "%@ (%@): %.3f%%%@", p.label, p.symbol, p.price, change)
            lines.append("URL: \(p.url)")
            lines.append(snippet)
            sources.append(AIToolSource(title: "US \(p.label)", url: p.url, snippet: snippet))
            if i < points.count - 1 { lines.append("") }
        }
        lines.append("</search_results>")
        if !errors.isEmpty {
            lines.append("Partial errors: \(errors.joined(separator: "; "))")
        }

        return .success(
            sources: sources,
            snippets: sources.map(\.snippet),
            rawForModel: lines.joined(separator: "\n")
        )
    }

    private static func fetchYahooIndex(
        symbol: String,
        label: String,
        runtime: WebSearchRuntimeConfig
    ) async throws -> YieldPoint {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        // query2 对部分网络更稳；仍走设置代理
        let hosts = ["query2.finance.yahoo.com", "query1.finance.yahoo.com"]
        var lastError: Error = URLError(.cannotConnectToHost)
        for host in hosts {
            let urlString = "https://\(host)/v8/finance/chart/\(encoded)?interval=1d&range=5d"
            guard let url = URL(string: urlString) else { continue }
            do {
                let (data, http) = try await WebResearchHTTPClient.get(
                    url: url,
                    runtime: runtime,
                    timeout: 10,
                    headers: ["Accept": "application/json"]
                )
                guard (200..<300).contains(http.statusCode) else {
                    lastError = URLError(.badServerResponse)
                    continue
                }
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let chart = obj["chart"] as? [String: Any],
                      let results = chart["result"] as? [[String: Any]],
                      let first = results.first,
                      let meta = first["meta"] as? [String: Any] else {
                    lastError = URLError(.cannotParseResponse)
                    continue
                }
                let price = doubleValue(meta["regularMarketPrice"])
                    ?? doubleValue(meta["previousClose"])
                guard let price else {
                    lastError = URLError(.cannotParseResponse)
                    continue
                }
                let prev = doubleValue(meta["chartPreviousClose"]) ?? doubleValue(meta["previousClose"])
                return YieldPoint(
                    symbol: symbol,
                    label: label,
                    price: price,
                    prevClose: prev,
                    url: "https://finance.yahoo.com/quote/\(encoded)"
                )
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }
}
