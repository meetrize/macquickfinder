import Foundation

/// 会话级联网模式（输入区芯片可覆盖）。
enum WebResearchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case light
    case deep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return L10n.Settings.AI.WebResearch.modeOff
        case .light: return L10n.Settings.AI.WebResearch.modeLight
        case .deep: return L10n.Settings.AI.WebResearch.modeDeep
        }
    }
}

/// 设置级门控（与 Skills 同构：`off` / `suggest` / `auto`）。
enum WebResearchGate: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case suggest
    case auto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return L10n.Settings.AI.WebResearch.gateOff
        case .suggest: return L10n.Settings.AI.WebResearch.gateSuggest
        case .auto: return L10n.Settings.AI.WebResearch.gateAuto
        }
    }
}

/// Light 检索后端。
enum WebSearchBackendKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case tinysearchMCP
    case tinysearchHTTP

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n.Settings.AI.WebResearch.backendNone
        case .tinysearchMCP: return L10n.Settings.AI.WebResearch.backendTinysearchMCP
        case .tinysearchHTTP: return L10n.Settings.AI.WebResearch.backendTinysearchHTTP
        }
    }
}

/// Deep 研究后端。
enum DeepResearchBackendKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case agenticResearchMCP
    case agenticResearchHTTP

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n.Settings.AI.WebResearch.backendNone
        case .agenticResearchMCP: return L10n.Settings.AI.WebResearch.backendDeepMCP
        case .agenticResearchHTTP: return L10n.Settings.AI.WebResearch.backendDeepHTTP
        }
    }
}

/// 联网检索运行时与预算（设置持久化）。
struct WebSearchRuntimeConfig: Equatable, Sendable {
    var lightBackend: WebSearchBackendKind
    /// stdio MCP：可执行文件路径（空则自动探测 `uvx`）。
    var lightExecutable: String
    /// stdio MCP：参数（空则用 TinySearch 默认 uvx 参数）。
    var lightArguments: [String]
    /// HTTP baseURL（仅 `tinysearchHTTP`）。
    var lightBaseURL: String

    var deepBackend: DeepResearchBackendKind
    var deepExecutable: String
    var deepArguments: [String]
    var deepBaseURL: String

    /// Light 单次工具调用超时（秒）。
    var lightTimeoutSeconds: Int
    /// Deep 整次研究超时（秒）。
    var deepTimeoutSeconds: Int
    /// Light Agent 环最大工具轮次。
    var maxToolRounds: Int
    /// `web_search` 每 query 最多结果条数。
    var maxSearchResults: Int
    /// 单轮最多 `web_fetch` URL 数。
    var maxFetchURLs: Int
    /// 单页塞进模型的最大字符数。
    var maxFetchChars: Int
    /// 本机检索查询日志（默认关；从不上传）。
    var localQueryLogEnabled: Bool

    /// 是否为 TinySearch / MCP 子进程启用 HTTP 代理（如 Clash 7890）。
    var proxyEnabled: Bool
    /// 代理主机（默认 127.0.0.1）。
    var proxyHost: String
    /// 代理端口（默认 7890）。
    var proxyPort: Int
    /// 逗号分隔的 NO_PROXY / browser_proxy_bypass；空则用国内行情默认列表。
    var proxyBypass: String
    /// AI 网页预览（WKWebView）是否也走同一代理。macOS 14+ 生效；需本机代理已开（如 Clash :7890）。
    var previewProxyEnabled: Bool

    /// 级联：启用元宝 SearchPro（需本地已存 SecretId/SecretKey）。
    var yuanbaoEnabled: Bool
    /// 元宝结果使用 open_summary 模型友好摘要。
    var yuanbaoOpenSummary: Bool
    /// 级联：启用 open-websearch（npx，无 Key）。
    var openWebSearchEnabled: Bool
    /// open-websearch 引擎列表（逗号分隔，默认 baidu）。
    var openWebSearchEngines: String

    static let `default` = WebSearchRuntimeConfig(
        lightBackend: .tinysearchMCP,
        lightExecutable: "",
        lightArguments: [],
        lightBaseURL: "http://127.0.0.1:8765",
        deepBackend: .none,
        deepExecutable: "",
        deepArguments: [],
        deepBaseURL: "http://127.0.0.1:8766",
        lightTimeoutSeconds: 25,
        deepTimeoutSeconds: 180,
        maxToolRounds: 3,
        maxSearchResults: 3,
        maxFetchURLs: 2,
        maxFetchChars: 6_000,
        localQueryLogEnabled: false,
        proxyEnabled: false,
        proxyHost: "127.0.0.1",
        proxyPort: 7890,
        proxyBypass: "",
        previewProxyEnabled: true,
        yuanbaoEnabled: true,
        yuanbaoOpenSummary: true,
        openWebSearchEnabled: true,
        // bing 摘要更完整；baidu 作国内兜底。MCP 入参会拆成数组。
        openWebSearchEngines: "bing,baidu"
    )

    /// `http://host:port`；未启用或非法时返回 nil。
    func resolvedProxyURLString() -> String? {
        guard proxyEnabled else { return nil }
        return resolvedProxyEndpointString()
    }

    /// 主机:端口形式的合法代理端点；不检查开关。
    func resolvedProxyEndpointString() -> String? {
        let host = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, (1...65_535).contains(proxyPort) else { return nil }
        return "http://\(host):\(proxyPort)"
    }

    /// 预览 WKWebView 是否应走代理（总开关 + 预览开关）。
    var shouldProxyAIPreview: Bool {
        proxyEnabled && previewProxyEnabled && resolvedProxyEndpointString() != nil
    }

    var resolvedPreviewProxyHost: String? {
        guard shouldProxyAIPreview else { return nil }
        let host = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return host.isEmpty ? nil : host
    }

    var resolvedPreviewProxyPort: Int? {
        guard shouldProxyAIPreview else { return nil }
        return proxyPort
    }

    func resolvedProxyBypass() -> String {
        let trimmed = proxyBypass.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return TinySearchRuntimeSupport.defaultProxyBypassHosts
        }
        return trimmed
    }

    /// 用于判断 MCP 客户端是否需因代理/超时变更而重建。
    var lightProcessFingerprint: String {
        "\(resolvedLightExecutable())|\(resolvedLightArguments().joined(separator: " "))|\(lightTimeoutSeconds)|\(resolvedProxyURLString() ?? "")|\(resolvedProxyBypass())"
    }

    /// TinySearch 官方推荐的 uvx 启动参数（不含可执行文件名）。
    static let defaultTinySearchUVXArguments: [String] = [
        "--python", "3.12",
        "--from", "tinysuite-search[server]",
        "tinysearch",
    ]

    /// agentic-research-engine MCP：`python -m engine.mcp.server`
    static let defaultDeepResearchArguments: [String] = [
        "-m", "engine.mcp.server",
    ]

    func resolvedLightExecutable() -> String {
        let trimmed = lightExecutable.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return "uvx"
    }

    func resolvedLightArguments() -> [String] {
        if lightArguments.isEmpty {
            return Self.defaultTinySearchUVXArguments
        }
        return lightArguments
    }

    func resolvedDeepExecutable() -> String {
        let trimmed = deepExecutable.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return "python3"
    }

    func resolvedDeepArguments() -> [String] {
        if deepArguments.isEmpty {
            return Self.defaultDeepResearchArguments
        }
        return deepArguments
    }
}

extension WebSearchRuntimeConfig: Codable {
    enum CodingKeys: String, CodingKey {
        case lightBackend, lightExecutable, lightArguments, lightBaseURL
        case deepBackend, deepExecutable, deepArguments, deepBaseURL
        case lightTimeoutSeconds, deepTimeoutSeconds, maxToolRounds
        case maxSearchResults, maxFetchURLs, maxFetchChars, localQueryLogEnabled
        case proxyEnabled, proxyHost, proxyPort, proxyBypass, previewProxyEnabled
        case yuanbaoEnabled, yuanbaoOpenSummary, openWebSearchEnabled, openWebSearchEngines
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = WebSearchRuntimeConfig.default
        lightBackend = try c.decodeIfPresent(WebSearchBackendKind.self, forKey: .lightBackend) ?? defaults.lightBackend
        lightExecutable = try c.decodeIfPresent(String.self, forKey: .lightExecutable) ?? defaults.lightExecutable
        lightArguments = try c.decodeIfPresent([String].self, forKey: .lightArguments) ?? defaults.lightArguments
        lightBaseURL = try c.decodeIfPresent(String.self, forKey: .lightBaseURL) ?? defaults.lightBaseURL
        deepBackend = try c.decodeIfPresent(DeepResearchBackendKind.self, forKey: .deepBackend) ?? defaults.deepBackend
        deepExecutable = try c.decodeIfPresent(String.self, forKey: .deepExecutable) ?? defaults.deepExecutable
        deepArguments = try c.decodeIfPresent([String].self, forKey: .deepArguments) ?? defaults.deepArguments
        deepBaseURL = try c.decodeIfPresent(String.self, forKey: .deepBaseURL) ?? defaults.deepBaseURL
        lightTimeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .lightTimeoutSeconds) ?? defaults.lightTimeoutSeconds
        deepTimeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .deepTimeoutSeconds) ?? defaults.deepTimeoutSeconds
        maxToolRounds = try c.decodeIfPresent(Int.self, forKey: .maxToolRounds) ?? defaults.maxToolRounds
        maxSearchResults = try c.decodeIfPresent(Int.self, forKey: .maxSearchResults) ?? defaults.maxSearchResults
        maxFetchURLs = try c.decodeIfPresent(Int.self, forKey: .maxFetchURLs) ?? defaults.maxFetchURLs
        maxFetchChars = try c.decodeIfPresent(Int.self, forKey: .maxFetchChars) ?? defaults.maxFetchChars
        localQueryLogEnabled = try c.decodeIfPresent(Bool.self, forKey: .localQueryLogEnabled) ?? defaults.localQueryLogEnabled
        proxyEnabled = try c.decodeIfPresent(Bool.self, forKey: .proxyEnabled) ?? defaults.proxyEnabled
        proxyHost = try c.decodeIfPresent(String.self, forKey: .proxyHost) ?? defaults.proxyHost
        proxyPort = try c.decodeIfPresent(Int.self, forKey: .proxyPort) ?? defaults.proxyPort
        proxyBypass = try c.decodeIfPresent(String.self, forKey: .proxyBypass) ?? defaults.proxyBypass
        previewProxyEnabled = try c.decodeIfPresent(Bool.self, forKey: .previewProxyEnabled) ?? defaults.previewProxyEnabled
        yuanbaoEnabled = try c.decodeIfPresent(Bool.self, forKey: .yuanbaoEnabled) ?? defaults.yuanbaoEnabled
        yuanbaoOpenSummary = try c.decodeIfPresent(Bool.self, forKey: .yuanbaoOpenSummary) ?? defaults.yuanbaoOpenSummary
        openWebSearchEnabled = try c.decodeIfPresent(Bool.self, forKey: .openWebSearchEnabled) ?? defaults.openWebSearchEnabled
        openWebSearchEngines = try c.decodeIfPresent(String.self, forKey: .openWebSearchEngines) ?? defaults.openWebSearchEngines
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lightBackend, forKey: .lightBackend)
        try c.encode(lightExecutable, forKey: .lightExecutable)
        try c.encode(lightArguments, forKey: .lightArguments)
        try c.encode(lightBaseURL, forKey: .lightBaseURL)
        try c.encode(deepBackend, forKey: .deepBackend)
        try c.encode(deepExecutable, forKey: .deepExecutable)
        try c.encode(deepArguments, forKey: .deepArguments)
        try c.encode(deepBaseURL, forKey: .deepBaseURL)
        try c.encode(lightTimeoutSeconds, forKey: .lightTimeoutSeconds)
        try c.encode(deepTimeoutSeconds, forKey: .deepTimeoutSeconds)
        try c.encode(maxToolRounds, forKey: .maxToolRounds)
        try c.encode(maxSearchResults, forKey: .maxSearchResults)
        try c.encode(maxFetchURLs, forKey: .maxFetchURLs)
        try c.encode(maxFetchChars, forKey: .maxFetchChars)
        try c.encode(localQueryLogEnabled, forKey: .localQueryLogEnabled)
        try c.encode(proxyEnabled, forKey: .proxyEnabled)
        try c.encode(proxyHost, forKey: .proxyHost)
        try c.encode(proxyPort, forKey: .proxyPort)
        try c.encode(proxyBypass, forKey: .proxyBypass)
        try c.encode(previewProxyEnabled, forKey: .previewProxyEnabled)
        try c.encode(yuanbaoEnabled, forKey: .yuanbaoEnabled)
        try c.encode(yuanbaoOpenSummary, forKey: .yuanbaoOpenSummary)
        try c.encode(openWebSearchEnabled, forKey: .openWebSearchEnabled)
        try c.encode(openWebSearchEngines, forKey: .openWebSearchEngines)
    }
}
