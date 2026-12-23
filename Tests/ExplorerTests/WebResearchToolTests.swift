import XCTest
@testable import Explorer

final class WebResearchToolTests: XCTestCase {
    func testURLPolicyBlocksPrivateHosts() {
        XCTAssertEqual(
            AIToolURLPolicy.validatePublicHTTPURL("http://127.0.0.1/x").isFailure,
            true
        )
        XCTAssertEqual(
            AIToolURLPolicy.validatePublicHTTPURL("http://192.168.1.1/x").isFailure,
            true
        )
        XCTAssertEqual(
            AIToolURLPolicy.validatePublicHTTPURL("file:///etc/passwd").isFailure,
            true
        )
        XCTAssertEqual(
            AIToolURLPolicy.validatePublicHTTPURL("https://example.com/a").isSuccess,
            true
        )
    }

    func testTruncate() {
        let long = String(repeating: "a", count: 100)
        let out = AIToolResultTruncator.truncate(long, maxChars: 10)
        XCTAssertTrue(out.hasSuffix("…[truncated]"))
        XCTAssertEqual(out.count, 10 + "\n…[truncated]".count)
    }

    func testMeoFindToolsFenceParse() {
        let content = """
        Looking up…
        ```meofind-tools
        {"tool":"web_search","args":{"items":[{"query":"swift concurrency"}]}}
        ```
        """
        let calls = MeoFindToolsParser.extractCalls(from: content)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].tool, .webSearch)
        let q = (calls[0].arguments["items"] as? [[String: Any]])?.first?["query"] as? String
        XCTAssertEqual(q, "swift concurrency")
        let stripped = MeoFindToolsParser.strippingToolFences(from: content)
        XCTAssertFalse(stripped.contains("meofind-tools"))
        XCTAssertTrue(stripped.contains("Looking up"))
    }

    func testMeoFindToolsJSONArrayInJsonFence() {
        let content = """
        搜索接口只返回了结果页链接，没有行情数据。我直接尝试抓取行情接口和行情页面。
        ```json
        [
          {"tool": "web_fetch", "args": {"url": "http://qt.gtimg.cn/q=sz000158"}},
          {"tool": "web_fetch", "args": {"url": "https://quote.eastmoney.com/sz000158.html"}},
          {"tool": "web_search", "args": {"query": "常山北明 000158 股票 实时行情"}}
        ]
        ```
        """
        let calls = MeoFindToolsParser.extractCalls(from: content)
        XCTAssertEqual(calls.count, 3)
        XCTAssertEqual(calls[0].tool, .webFetch)
        let url = (calls[0].arguments["items"] as? [[String: Any]])?.first?["url"] as? String
        XCTAssertEqual(url, "http://qt.gtimg.cn/q=sz000158")
        XCTAssertEqual(calls[2].tool, .webSearch)
        let q = (calls[2].arguments["items"] as? [[String: Any]])?.first?["query"] as? String
        XCTAssertEqual(q, "常山北明 000158 股票 实时行情")

        let stripped = MeoFindToolsParser.strippingToolFences(from: content)
        XCTAssertFalse(stripped.contains("web_fetch"))
        XCTAssertTrue(stripped.contains("行情数据"))
    }

    func testMeoFindToolsBareArrayWithoutFence() {
        let content = """
        继续查询。
        [
          {"tool":"web_search","args":{"query":"MeoFind"}},
          {"tool":"web_fetch","args":{"url":"https://example.com/a"}}
        ]
        """
        let calls = MeoFindToolsParser.extractCalls(from: content)
        XCTAssertEqual(calls.count, 2)
        let stripped = MeoFindToolsParser.strippingToolFences(from: content)
        XCTAssertTrue(stripped.contains("继续查询"))
        XCTAssertFalse(stripped.contains("web_search"))
    }

    func testNormalizeArgumentsFlatURLAndQuery() {
        let fetch = MeoFindToolsParser.normalizeArguments(
            tool: .webFetch,
            args: ["url": "https://example.com/x", "query": "price"]
        )
        let fetchItems = fetch["items"] as? [[String: Any]]
        XCTAssertEqual(fetchItems?.count, 1)
        XCTAssertEqual(fetchItems?.first?["url"] as? String, "https://example.com/x")
        XCTAssertEqual(fetchItems?.first?["query"] as? String, "price")

        let search = MeoFindToolsParser.normalizeArguments(
            tool: .webSearch,
            args: ["query": "hello"]
        )
        let searchItems = search["items"] as? [[String: Any]]
        XCTAssertEqual(searchItems?.first?["query"] as? String, "hello")
    }

    func testNormalizeSearchCapsResults() {
        let sources = (1...10).map {
            AIToolSource(title: "t\($0)", url: "https://example.com/\($0)", snippet: "s\($0)")
        }
        let result = AIToolResultTruncator.normalizeSearch(sources: sources, maxResults: 3)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.sources.count, 3)
        XCTAssertTrue(result.rawForModel.contains("<search_results>"))
    }

    @MainActor
    func testRegistryHidesToolsWhenGateOff() async {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("web-research-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = WebResearchStore(supportDirectory: dir)
        store.gate = .off
        store.applyDoctorReport(WebResearchDoctorReport(status: .green, summary: "ok", detail: ""))

        let registry = AIToolRegistry(web: store)
        registry.register(FakeWebSearchAdapter())
        XCTAssertTrue(registry.availableDefinitions(sessionMode: .light).isEmpty)

        store.gate = .suggest
        store.applyDoctorReport(WebResearchDoctorReport(status: .green, summary: "ok", detail: ""))
        let defs = registry.availableDefinitions(sessionMode: .light)
        XCTAssertEqual(Set(defs.map(\.name)), [.webSearch, .webFetch])

        let blocked = await registry.invoke(
            name: .webFetch,
            arguments: ["items": [["url": "http://10.0.0.1/secret"]]],
            sessionMode: .light
        )
        XCTAssertFalse(blocked.ok)
    }

    @MainActor
    func testFakeAdapterSearch() async throws {
        let adapter = FakeWebSearchAdapter()
        let result = try await adapter.invoke(
            name: .webSearch,
            arguments: ["items": [["query": "test"]]]
        )
        XCTAssertTrue(result.ok)
        XCTAssertFalse(result.sources.isEmpty)
    }

    func testRouterSuggestsDeepForComparison() {
        let deep = WebResearchRouter.evaluate(prompt: "请对比 A 与 B 的优缺点并做全面调研")
        XCTAssertTrue(deep.needsDeep)
        XCTAssertGreaterThanOrEqual(deep.confidence, 0.45)

        let light = WebResearchRouter.evaluate(prompt: "Swift 最新版本是多少")
        XCTAssertFalse(light.needsDeep)
    }

    func testStockQuoteFastPathResolvesTickers() {
        XCTAssertEqual(StockQuoteFastPath.resolveGtimgCode(fromQuery: "帮我查一下特斯拉的股价"), "usTSLA")
        XCTAssertEqual(StockQuoteFastPath.resolveGtimgCode(fromQuery: "NVDA stock price"), "usNVDA")
        XCTAssertEqual(StockQuoteFastPath.resolveGtimgCode(fromQuery: "招商银行 股价"), "sh600036")
        XCTAssertEqual(StockQuoteFastPath.resolveGtimgCode(fromQuery: "000158 行情"), "sz000158")
        XCTAssertEqual(StockQuoteFastPath.quoteURL(forGtimgCode: "usTSLA"), "https://qt.gtimg.cn/q=usTSLA")
        XCTAssertEqual(
            StockQuoteFastPath.upgradedHTTPSIfNeeded("http://qt.gtimg.cn/q=usTSLA"),
            "https://qt.gtimg.cn/q=usTSLA"
        )
    }

    func testWebResearchRecoveryDetectsAllFailed() {
        XCTAssertTrue(WebResearchRecovery.allToolsFailed([
            "Tool web_fetch result:\nError: App Transport Security",
        ]))
        XCTAssertTrue(WebResearchRecovery.lacksUsableEvidence([
            "Tool web_search result:\n<results />",
        ]))
        XCTAssertTrue(WebResearchRecovery.lacksUsableEvidence([
            "Tool web_fetch result:\nError: HTTP 404",
        ]))
        XCTAssertFalse(WebResearchRecovery.allToolsFailed([
            "Tool web_search result:\n<search_results>\n现价 393.33\n",
        ]))
        XCTAssertTrue(MarketDataFastPath.isTreasuryQuery("帮我查下最新的美债利息"))
        XCTAssertFalse(MarketDataFastPath.isTreasuryQuery("特斯拉股价"))
        XCTAssertTrue(CommodityQuoteFastPath.isGoldQuery("帮我查一下现货黄金的价格"))
        XCTAssertFalse(CommodityQuoteFastPath.isGoldQuery("帮我查下最新的美债利息"))
        XCTAssertNil(StockQuoteFastPath.resolveGtimgCode(fromQuery: "现货黄金价格 XAU"))
    }

    func testFinanceRecoveryUsesCurrentQueryOnly() {
        let treasury = AIChatMessage(role: .user, content: "帮我查下最新的美债利息")
        let gold = AIChatMessage(role: .user, content: "帮我查一下现货黄金的价格")
        XCTAssertEqual(
            WebResearchRecovery.recentFinanceQuery(from: [treasury, gold]),
            "帮我查一下现货黄金的价格"
        )
        XCTAssertTrue(CommodityQuoteFastPath.isGoldQuery(
            WebResearchRecovery.recentFinanceQuery(from: [treasury, gold]) ?? ""
        ))
        XCTAssertFalse(MarketDataFastPath.isTreasuryQuery(
            WebResearchRecovery.recentFinanceQuery(from: [treasury, gold]) ?? ""
        ))
    }

    func testYuanbaoTC3SignatureStable() {
        // 固定输入下 HMAC 长度与 hex 形态稳定（不依赖真实密钥网络）。
        let hex = YuanbaoSearchClient.TestHooks.sha256Hex(Data("abc".utf8))
        XCTAssertEqual(hex.count, 64)
        XCTAssertEqual(
            hex,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testWebResearchPathTraceSummary() {
        var builder = WebResearchPathBuilder(tool: "web_search")
        builder.fail(.openWebSearch, detail: "empty")
        builder.succeed(.yuanbao, detail: "Industry=finance")
        let trace = builder.build()
        XCTAssertEqual(trace.winner, .yuanbao)
        XCTAssertEqual(trace.steps.count, 2)
        XCTAssertTrue(trace.compactSummary.contains(L10n.AI.WebResearch.pathYuanbao))
        XCTAssertTrue(trace.compactSummary.contains(L10n.AI.WebResearch.pathHit))
    }

    func testGoldFastPathFetchXAU() async throws {
        let quote = try await CommodityQuoteFastPath.fetchGoldQuote(code: "hf_XAU")
        XCTAssertFalse(quote.price.isEmpty)
        XCTAssertNotNil(Double(quote.price))
        let result = CommodityQuoteFastPath.searchResult(from: quote)
        XCTAssertTrue(result.ok)
        XCTAssertTrue(result.rawForModel.lowercased().contains("xau") || result.rawForModel.contains("黄金"))
    }

    func testTreasuryFastPathFetchOfficialXML() async throws {
        let result = try await MarketDataFastPath.fetchTreasuryYields(runtime: .default)
        try XCTSkipIf(!result.ok, "Treasury 快路径不可用: \(result.errorMessage ?? result.rawForModel)")
        let raw = result.rawForModel.lowercased()
        XCTAssertTrue(raw.contains("10-year") || raw.contains("dgs10") || raw.contains("^tnx"))
        XCTAssertTrue(raw.contains("%") || raw.contains("4.") || raw.contains("5."))
        XCTAssertFalse(result.sources.isEmpty)
    }

    func testStockQuoteFastPathFetchTSLA() async throws {
        let quote = try await StockQuoteFastPath.fetchQuote(gtimgCode: "usTSLA")
        XCTAssertFalse(quote.price.isEmpty)
        XCTAssertTrue(Double(quote.price) != nil)
        let result = StockQuoteFastPath.searchResult(from: quote)
        XCTAssertTrue(result.ok)
        XCTAssertTrue(result.rawForModel.contains("现价"))
    }

    func testProxyURLResolutionAndLegacyDecode() throws {
        var runtime = WebSearchRuntimeConfig.default
        XCTAssertNil(runtime.resolvedProxyURLString())
        runtime.proxyEnabled = true
        runtime.proxyHost = "127.0.0.1"
        runtime.proxyPort = 7890
        XCTAssertEqual(runtime.resolvedProxyURLString(), "http://127.0.0.1:7890")
        XCTAssertTrue(runtime.resolvedProxyBypass().contains("eastmoney.com"))

        let legacy = """
        {"lightBackend":"tinysearchMCP","lightExecutable":"","lightArguments":[],"lightBaseURL":"http://127.0.0.1:8765","deepBackend":"none","deepExecutable":"","deepArguments":[],"deepBaseURL":"http://127.0.0.1:8766","lightTimeoutSeconds":45,"deepTimeoutSeconds":180,"maxToolRounds":3,"maxSearchResults":5,"maxFetchURLs":3,"maxFetchChars":12000,"localQueryLogEnabled":false}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(WebSearchRuntimeConfig.self, from: legacy)
        XCTAssertFalse(decoded.proxyEnabled)
        XCTAssertEqual(decoded.proxyHost, "127.0.0.1")
        XCTAssertEqual(decoded.proxyPort, 7890)

        let env = TinySearchRuntimeSupport.processEnvironment(runtime: runtime)
        XCTAssertEqual(env["HTTPS_PROXY"], "http://127.0.0.1:7890")
        XCTAssertEqual(env["TINYSEARCH_BROWSER_PROXY_SERVER"], "http://127.0.0.1:7890")
        XCTAssertFalse(env["TINYSEARCH_CONFIG_PATH", default: ""].isEmpty)
    }

    func testDeepResearchPayloadParse() {
        let json = """
        {
          "answer": "Qdrant is written in Rust.",
          "verified_claims": ["Qdrant uses Rust."],
          "unverified_claims": ["It is always faster than X."],
          "sources": [{"title": "Docs", "url": "https://example.com/docs", "snippet": "Rust"}]
        }
        """
        let result = DeepResearchAdapter.parseResearchPayload(json, maxChars: 4000)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.deepPacket?.answer, "Qdrant is written in Rust.")
        XCTAssertEqual(result.deepPacket?.verifiedClaims.count, 1)
        XCTAssertEqual(result.sources.count, 1)
        XCTAssertTrue(result.rawForModel.contains("Verified claims"))
    }

    func testOpenWebSearchParsesResultsEnvelope() {
        // 现行 open-websearch MCP 返回对象包，不是顶层数组；旧解析会把 engines 数组截坏。
        let payload = """
        {
          "query": "南京天气",
          "engines": ["baidu"],
          "totalResults": 2,
          "results": [
            {
              "title": "南京-天气预报",
              "url": "https://www.weather.com.cn/weather/101190101.shtml",
              "description": "",
              "engine": "baidu"
            },
            {
              "title": "Nanjing Weather",
              "url": "https://example.com/nj",
              "description": "Sunny 18C",
              "engine": "bing"
            }
          ]
        }
        """
        let result = OpenWebSearchAdapter.parseSearchJSON(payload, maxResults: 5, query: "南京天气")
        XCTAssertTrue(result.ok, result.errorMessage ?? result.rawForModel)
        XCTAssertEqual(result.sources.count, 2)
        XCTAssertTrue(result.rawForModel.contains("weather.com.cn"))
        XCTAssertFalse(WebResearchRecovery.lacksUsableEvidence([result.rawForModel]))
    }

    func testOpenWebSearchParsesLegacyArray() {
        let payload = """
        [
          {"title":"A","url":"https://a.example","description":"alpha","engine":"bing"}
        ]
        """
        let result = OpenWebSearchAdapter.parseSearchJSON(payload, maxResults: 3, query: "A")
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.sources.count, 1)
    }

    func testBareQueryJSONInfersWebSearch() {
        // 模型常漏写 tool，只吐 query → 以前不执行且气泡残留源码。
        let raw = #"{"query":"中国 各省 常住人口 1982 1990 2000 2010 2020 历年 数据 统计年鉴 表"}"#
        let calls = MeoFindToolsParser.extractCalls(from: raw)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].tool, .webSearch)
        let q = (calls[0].arguments["items"] as? [[String: Any]])?.first?["query"] as? String
        XCTAssertTrue(q?.contains("常住人口") == true)

        let stripped = MeoFindToolsParser.strippingToolFences(from: raw)
        XCTAssertFalse(stripped.contains("常住人口"))
        XCTAssertTrue(stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        let segments = AIStreamingContentPresenter.segments(from: raw)
        XCTAssertTrue(segments.contains {
            if case .meofindTools = $0 { return true }
            return false
        })
    }

    func testBareURLJSONInfersWebFetch() {
        let raw = #"{"url":"https://www.stats.gov.cn/example"}"#
        let calls = MeoFindToolsParser.extractCalls(from: raw)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].tool, .webFetch)
    }

    func testActionOpJSONNotStolenByToolsParser() {
        let raw = #"{"op":"open","url":"/tmp/a.html"}"#
        XCTAssertTrue(MeoFindToolsParser.extractCalls(from: raw).isEmpty)
        let actions = AIActionParser.decodeActions(raw)
        XCTAssertEqual(actions.count, 1)
        XCTAssertEqual(actions[0].op, .open)
    }

    func testIncompleteMeofindToolsFenceIsStrippedAndDetected() {
        // 复现：前言 + 未闭合围栏 → 以前剥离失败，UI 永久「正在准备联网检索」。
        let content = """
        我会按规则只在

        ```meofind-tools
        """
        XCTAssertTrue(MeoFindToolsParser.looksLikeToolsAttempt(content))
        XCTAssertTrue(MeoFindToolsParser.extractCalls(from: content).isEmpty)
        let stripped = MeoFindToolsParser.strippingToolFences(from: content)
        XCTAssertFalse(stripped.contains("meofind-tools"))
        XCTAssertTrue(stripped.contains("我会按规则只在"))
        XCTAssertFalse(
            WebResearchRecovery.incompleteToolsFenceFollowUpInstruction().isEmpty
        )
    }

    func testUnclosedToolsFenceWithPartialJSONStillExtracts() {
        let content = """
        ```meofind-tools
        {"tool":"web_search","args":{"query":"测试一下"}}
        """
        let calls = MeoFindToolsParser.extractCalls(from: content)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].tool, .webSearch)
        let stripped = MeoFindToolsParser.strippingToolFences(from: content)
        XCTAssertFalse(stripped.contains("meofind-tools"))
        XCTAssertTrue(stripped.isEmpty)
    }
}

private extension Result {
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
