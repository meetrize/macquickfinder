import Foundation

/// Light 检索级联：元宝 → open-websearch → TinySearch。
/// 不再做「行情快路径」抢跑：命中面太窄，通用查询几乎总是未命中，干扰路径展示。
final class CascadingLightSearchAdapter: AIToolAdapter, @unchecked Sendable {
    let id = "light-cascade"

    private let web: WebResearchStore
    private let tiny: TinySearchAdapter
    private let openWeb: OpenWebSearchAdapter

    init(web: WebResearchStore, tiny: TinySearchAdapter, openWeb: OpenWebSearchAdapter) {
        self.web = web
        self.tiny = tiny
        self.openWeb = openWeb
    }

    func supportedTools() -> Set<AIToolName> {
        [.webSearch, .webFetch]
    }

    func invoke(name: AIToolName, arguments: [String: Any]) async throws -> AIToolResult {
        let runtime = await MainActor.run { web.runtime }
        switch name {
        case .webSearch:
            return try await searchCascade(arguments: arguments, runtime: runtime)
        case .webFetch:
            return try await fetchCascade(arguments: arguments, runtime: runtime)
        case .deepResearch:
            return .failure(L10n.AI.WebResearch.noAdapter)
        }
    }

    // MARK: - Search

    private func searchCascade(
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult {
        let normalized = MeoFindToolsParser.normalizeArguments(tool: .webSearch, args: arguments)
        let items = try TinySearchAdapter.parseSearchItemsPublic(normalized)
        let query = (items.first?["query"] as? String) ?? ""
        var path = WebResearchPathBuilder(tool: AIToolName.webSearch.rawValue)
        var errors: [String] = []

        // 1) 元宝（通用主路径）
        if runtime.yuanbaoEnabled, YuanbaoCredentialsStore.hasCredentials() {
            let industry = Self.suggestIndustry(for: query)
            let result = try? await YuanbaoSearchClient.search(
                query: query,
                maxResults: runtime.maxSearchResults,
                runtime: runtime,
                industry: industry,
                freshness: nil
            )
            if let result, result.ok, !WebResearchRecovery.lacksUsableEvidence([result.rawForModel]) {
                path.succeed(.yuanbao, detail: industry.map { "Industry=\($0)" })
                return finish(result, path: path, layerTag: "yuanbao")
            }
            let err = result?.errorMessage ?? result?.rawForModel ?? "yuanbao failed"
            path.fail(.yuanbao, detail: String(err.prefix(80)))
            errors.append(err)
        } else {
            path.skip(
                .yuanbao,
                detail: runtime.yuanbaoEnabled
                    ? L10n.Settings.AI.WebResearch.yuanbaoMissing
                    : L10n.AI.WebResearch.pathDisabled
            )
        }

        // 2) open-websearch
        if runtime.openWebSearchEnabled, openWeb.isAvailable {
            do {
                let result = try await openWeb.search(
                    query: query,
                    maxResults: runtime.maxSearchResults,
                    runtime: runtime
                )
                if result.ok, !WebResearchRecovery.lacksUsableEvidence([result.rawForModel]) {
                    path.succeed(.openWebSearch, detail: runtime.openWebSearchEngines)
                    return finish(result, path: path, layerTag: "open-websearch")
                }
                let err = result.errorMessage ?? "open-websearch empty"
                path.fail(.openWebSearch, detail: String(err.prefix(80)))
                errors.append(err)
            } catch {
                path.fail(.openWebSearch, detail: error.localizedDescription)
                errors.append(error.localizedDescription)
            }
        } else {
            path.skip(
                .openWebSearch,
                detail: runtime.openWebSearchEnabled
                    ? L10n.AI.WebResearch.pathNpxMissing
                    : L10n.AI.WebResearch.pathDisabled
            )
        }

        // 3) TinySearch 兜底
        if runtime.lightBackend != .none {
            let result = try await tiny.invokeBackendOnly(name: .webSearch, arguments: arguments)
            if result.ok, !WebResearchRecovery.lacksUsableEvidence([result.rawForModel]) {
                path.succeed(.tinySearch, detail: runtime.lightBackend.rawValue)
                return finish(result, path: path, layerTag: "tinysearch")
            }
            let err = result.errorMessage ?? result.rawForModel
            path.fail(.tinySearch, detail: String(err.prefix(80)))
            errors.append(err)
            let joined = errors.map { String($0.prefix(160)) }.joined(separator: " | ")
            return .failure("Cascade exhausted: \(joined)", pathTrace: path.build())
        }

        path.skip(.tinySearch, detail: L10n.AI.WebResearch.pathDisabled)
        let joined = errors.map { String($0.prefix(160)) }.joined(separator: " | ")
        return .failure(
            joined.isEmpty ? L10n.AI.WebResearch.noAdapter : "Cascade exhausted: \(joined)",
            pathTrace: path.build()
        )
    }

    // MARK: - Fetch

    private func fetchCascade(
        arguments: [String: Any],
        runtime: WebSearchRuntimeConfig
    ) async throws -> AIToolResult {
        var path = WebResearchPathBuilder(tool: AIToolName.webFetch.rawValue)
        path.skip(.yuanbao, detail: L10n.AI.WebResearch.pathFetchSkipYuanbao)

        // 仅当模型明确给出已知行情/官方 URL 时直连（非查询猜测）。
        if let direct = try await tiny.tryFastPathPublic(
            name: .webFetch,
            arguments: arguments,
            runtime: runtime
        ), direct.ok {
            path.succeed(.fastPath, detail: "direct URL")
            return finish(direct, path: path, layerTag: "direct-url")
        }

        let normalized = MeoFindToolsParser.normalizeArguments(tool: .webFetch, args: arguments)
        let items = try TinySearchAdapter.parseFetchItemsPublic(normalized, maxURLs: runtime.maxFetchURLs)
        let url = (items.first?["url"] as? String) ?? ""

        var errors: [String] = []

        if runtime.openWebSearchEnabled, openWeb.isAvailable, !url.isEmpty {
            do {
                let result = try await openWeb.fetch(
                    url: url,
                    maxChars: runtime.maxFetchChars,
                    runtime: runtime
                )
                if result.ok {
                    path.succeed(.openWebSearch, detail: URL(string: url)?.host)
                    return finish(result, path: path, layerTag: "open-websearch")
                }
                let err = result.errorMessage ?? "open-websearch fetch fail"
                path.fail(.openWebSearch, detail: String(err.prefix(80)))
                errors.append(err)
            } catch {
                path.fail(.openWebSearch, detail: error.localizedDescription)
                errors.append(error.localizedDescription)
            }
        } else {
            path.skip(.openWebSearch, detail: L10n.AI.WebResearch.pathDisabled)
        }

        if runtime.lightBackend != .none {
            let result = try await tiny.invokeBackendOnly(name: .webFetch, arguments: arguments)
            if result.ok {
                path.succeed(.tinySearch, detail: runtime.lightBackend.rawValue)
                return finish(result, path: path, layerTag: "tinysearch")
            }
            path.fail(.tinySearch, detail: String((result.errorMessage ?? result.rawForModel).prefix(80)))
            var next = result
            next.pathTrace = path.build()
            return next
        }

        path.skip(.tinySearch, detail: L10n.AI.WebResearch.pathDisabled)
        return .failure(
            errors.isEmpty ? L10n.AI.WebResearch.noAdapter : errors.joined(separator: " | "),
            pathTrace: path.build()
        )
    }

    private static func suggestIndustry(for query: String) -> String? {
        let q = query.lowercased()
        if CommodityQuoteFastPath.isGoldQuery(query)
            || MarketDataFastPath.isTreasuryQuery(query)
            || StockQuoteFastPath.resolveGtimgCode(fromQuery: query) != nil
            || q.contains("股价") || q.contains("stock") || q.contains("财经")
            || q.contains("黄金") || q.contains("gold") {
            return "finance"
        }
        return nil
    }

    private func finish(
        _ result: AIToolResult,
        path: WebResearchPathBuilder,
        layerTag: String
    ) -> AIToolResult {
        var next = result
        next.rawForModel = result.rawForModel + "\n[cascade:\(layerTag)]"
        next.pathTrace = path.build()
        return next
    }
}
