import Foundation

/// 工具注册表：按设置 / Doctor 决定对模型暴露哪些工具，并路由到 Adapter。
@MainActor
final class AIToolRegistry {
    static let shared = AIToolRegistry(web: WebResearchStore.shared)

    private var adapters: [String: any AIToolAdapter] = [:]
    private let web: WebResearchStore

    init(web: WebResearchStore) {
        self.web = web
    }

    func register(_ adapter: any AIToolAdapter) {
        adapters[adapter.id] = adapter
    }

    func unregister(id: String) {
        adapters.removeValue(forKey: id)
    }

    /// 当前可调用工具定义（门控 off 或 Doctor 红 → 空）。
    func availableDefinitions(sessionMode: WebResearchMode) -> [AIToolDefinition] {
        let mode = web.effectiveMode(sessionMode)
        guard mode != .off, web.toolsAllowed else { return [] }

        var defs: [AIToolDefinition] = []
        if mode == .light || mode == .deep {
            if hasAdapter(supporting: .webSearch) {
                defs.append(Self.webSearchDefinition(timeout: web.runtime.lightTimeoutSeconds))
            }
            if hasAdapter(supporting: .webFetch) {
                defs.append(Self.webFetchDefinition(timeout: web.runtime.lightTimeoutSeconds))
            }
        }
        if mode == .deep, hasAdapter(supporting: .deepResearch) {
            defs.append(Self.deepResearchDefinition(timeout: web.runtime.deepTimeoutSeconds))
        }
        return defs
    }

    func invoke(
        name: AIToolName,
        arguments: [String: Any],
        sessionMode: WebResearchMode
    ) async -> AIToolResult {
        let mode = web.effectiveMode(sessionMode)
        guard mode != .off else {
            return .failure(L10n.AI.WebResearch.disabled)
        }
        guard web.toolsAllowed else {
            return .failure(L10n.AI.WebResearch.runtimeNotReady)
        }
        if name == .deepResearch, mode != .deep {
            return .failure(L10n.AI.WebResearch.deepRequiresMode)
        }
        guard let adapter = adapters.values.first(where: { $0.supportedTools().contains(name) }) else {
            return .failure(L10n.AI.WebResearch.noAdapter)
        }
        do {
            return try await adapter.invoke(name: name, arguments: arguments)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func hasAdapter(supporting name: AIToolName) -> Bool {
        adapters.values.contains { $0.supportedTools().contains(name) }
    }

    // MARK: - Built-in schemas

    static func webSearchDefinition(timeout: Int) -> AIToolDefinition {
        AIToolDefinition(
            name: .webSearch,
            description: "Search the public web (app cascades Yuanbao → open-websearch → TinySearch). Pass a clear query for stocks/gold/news/weather. Avoid using this only to discover SERP pages. Then web_fetch 1–2 primary URLs if needed.",
            parameterSchema: [
                "type": "object",
                "properties": [
                    "items": [
                        "type": "array",
                        "minItems": 1,
                        "maxItems": 5,
                        "items": [
                            "type": "object",
                            "properties": [
                                "query": ["type": "string"],
                                "domains": [
                                    "type": "array",
                                    "items": ["type": "string"],
                                ],
                            ],
                            "required": ["query"],
                        ],
                    ],
                ],
                "required": ["items"],
            ],
            timeoutSeconds: timeout,
            requiresWebResearch: true
        )
    }

    static func webFetchDefinition(timeout: Int) -> AIToolDefinition {
        AIToolDefinition(
            name: .webFetch,
            description: "Fetch evidence from public http(s) URLs. Prefer quote APIs like http://qt.gtimg.cn/q=usTSLA for stocks. Do not fetch search-engine result pages.",
            parameterSchema: [
                "type": "object",
                "properties": [
                    "items": [
                        "type": "array",
                        "minItems": 1,
                        "maxItems": 5,
                        "items": [
                            "type": "object",
                            "properties": [
                                "url": ["type": "string"],
                                "query": ["type": "string"],
                            ],
                            "required": ["url"],
                        ],
                    ],
                ],
                "required": ["items"],
            ],
            timeoutSeconds: timeout,
            requiresWebResearch: true
        )
    }

    static func deepResearchDefinition(timeout: Int) -> AIToolDefinition {
        AIToolDefinition(
            name: .deepResearch,
            description: "Run multi-step research with planning and claim verification. Use only for complex comparison / investigation questions when deep mode is on.",
            parameterSchema: [
                "type": "object",
                "properties": [
                    "question": ["type": "string"],
                    "domain": ["type": "string"],
                ],
                "required": ["question"],
            ],
            timeoutSeconds: timeout,
            requiresWebResearch: true
        )
    }
}
