import Foundation

/// 联网工具失败后的恢复：识别无证据、强制行情/美债/黄金补救，并驱动多轮续跑。
enum WebResearchRecovery {
    /// 工具回灌是否缺少可用证据（含 Error、空结果、404、超时）。
    static func lacksUsableEvidence(_ toolResultChunks: [String]) -> Bool {
        guard !toolResultChunks.isEmpty else { return true }
        return toolResultChunks.allSatisfy { chunk in
            !chunkHasUsableEvidence(chunk)
        }
    }

    static func allToolsFailed(_ toolResultChunks: [String]) -> Bool {
        lacksUsableEvidence(toolResultChunks)
    }

    private static func chunkHasUsableEvidence(_ chunk: String) -> Bool {
        let lower = chunk.lowercased()
        if lower.contains("error:")
            || lower.contains("app transport security")
            || lower.contains("timed out")
            || lower.contains("mcp call timed out")
            || lower.contains("http 404")
            || lower.contains("http 403")
            || lower.contains("http 401") {
            // 仍可能同一段里混有证据；下面再看正向信号
        }
        // 空结果
        if lower.contains("<results />")
            || lower.contains("<results/>")
            || lower.contains("<search_results>\n</search_results>")
            || lower.contains("<search_results></search_results>") {
            return false
        }
        if lower.contains("no results") || lower.contains("0 results") {
            return false
        }
        // 正向证据
        if lower.contains("现价")
            || lower.contains("regularmarketprice")
            || lower.contains("10-year")
            || lower.contains("bc_10year")
            || lower.contains("dgs10")
            || lower.contains("^tnx")
            || lower.contains("treasury")
            || lower.contains("yield curve")
            || lower.contains("hf_xau")
            || lower.contains("现货黄金")
            || lower.contains("[cascade:")
            || (lower.contains("<search_results>") && lower.contains("url:"))
            || (lower.contains("url: http") && !lower.contains("error:")) {
            if lower.contains("现价")
                || lower.contains("%")
                || lower.contains("yield")
                || lower.contains("bc_10year")
                || lower.contains("dgs10")
                || lower.contains("^tnx")
                || lower.contains("^tyx")
                || lower.contains("^fvx")
                || lower.contains("hf_xau")
                || lower.contains("hf_gc")
                || lower.contains("raw quote")
                || lower.contains("fast path")
                || lower.contains("treasury.gov")
                || lower.contains("yuanbao")
                || lower.contains("[cascade:") {
                return true
            }
            if lower.contains("<search_results>"), lower.contains("url:") {
                let hasSnippetLine = chunk
                    .components(separatedBy: .newlines)
                    .contains { line in
                        let t = line.trimmingCharacters(in: .whitespaces)
                        return !t.isEmpty
                            && !t.lowercased().hasPrefix("url:")
                            && !t.hasPrefix("[")
                            && !t.hasPrefix("<")
                            && t.count > 8
                    }
                return hasSnippetLine
            }
        }
        return false
    }

    /// 仅取**本轮**用户可见问句（从末尾找最近一条非 hidden 的 user），禁止扫历史串类。
    static func currentUserQuery(from messages: [AIChatMessage]) -> String? {
        for message in messages.reversed() {
            guard message.role == .user, message.hiddenFromUI != true else { continue }
            let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    /// 本轮问句若属金融品类则返回，否则 nil（不回退到更早的美债/股价）。
    static func recentFinanceQuery(from messages: [AIChatMessage]) -> String? {
        guard let text = currentUserQuery(from: messages) else { return nil }
        if CommodityQuoteFastPath.isGoldQuery(text)
            || MarketDataFastPath.isTreasuryQuery(text)
            || StockQuoteFastPath.resolveGtimgCode(fromQuery: text) != nil {
            return text
        }
        return nil
    }

    static func recentStockQuery(from messages: [AIChatMessage]) -> String? {
        recentFinanceQuery(from: messages)
    }

    /// 应用侧补救：严格按本轮问句类型分发，金/债/股互不串类。
    static func recoverFinanceEvidence(
        query: String,
        runtime: WebSearchRuntimeConfig
    ) async -> (text: String, sources: [AIToolSource])? {
        if CommodityQuoteFastPath.isGoldQuery(query),
           let code = CommodityQuoteFastPath.resolveGoldCode(fromQuery: query) {
            if let quote = try? await CommodityQuoteFastPath.fetchGoldQuote(code: code, runtime: runtime) {
                let result = CommodityQuoteFastPath.searchResult(from: quote)
                guard result.ok else { return nil }
                return (
                    """
                    Tool web_search result (app recovery — gold quote):
                    \(result.rawForModel)
                    """,
                    result.sources
                )
            }
            return nil
        }
        if MarketDataFastPath.isTreasuryQuery(query) {
            let result = try? await MarketDataFastPath.fetchTreasuryYields(runtime: runtime)
            if let result, result.ok {
                return (
                    """
                    Tool web_search result (app recovery — Yahoo/Treasury yields):
                    \(result.rawForModel)
                    """,
                    result.sources
                )
            }
            return nil
        }
        if let code = StockQuoteFastPath.resolveGtimgCode(fromQuery: query) {
            let lower = code.lowercased()
            if lower.contains("xau") || lower.contains("gold") { return nil }
            do {
                let quote = try await StockQuoteFastPath.fetchQuote(gtimgCode: code, runtime: runtime)
                let result = StockQuoteFastPath.searchResult(from: quote)
                guard result.ok else { return nil }
                return (
                    """
                    Tool web_search result (app recovery — HTTPS quote API):
                    \(result.rawForModel)
                    """,
                    result.sources
                )
            } catch {
                return nil
            }
        }
        return nil
    }

    static func recoverStockQuoteEvidence(query: String) async -> String? {
        let recovered = await recoverFinanceEvidence(query: query, runtime: .default)
        return recovered?.text
    }

    static func recoveryFollowUpInstruction(allFailed: Bool, isLastBudgetRound: Bool) -> String {
        if allFailed && !isLastBudgetRound {
            return """
            Previous tools FAILED or returned EMPTY evidence. Do NOT ask the user what to do yet.
            Retry NOW with one ```meofind-tools fence and a clearer web_search query
            (e.g. 特斯拉股价 / 现货黄金价格 / 美债收益率 / US Treasury yields).
            Prefer HTTPS primary sources if you web_fetch. Avoid broken stooq CSV URLs.
            """
        }
        if allFailed && isLastBudgetRound {
            return """
            Previous tools FAILED or were empty. If recovery evidence appears above, answer from it with citations.
            If still no evidence, say live data could not be retrieved — do not invent numbers.
            Do NOT ask the user to pick a data source unless recovery also failed.
            """
        }
        if isLastBudgetRound {
            return "Using only the tool results above, answer now with citations. Do NOT emit more tool fences. Do not ask the user to retry unless evidence is truly missing."
        }
        return """
        Using only the tool results above, continue your answer with citations.
        If evidence is empty/error/404/timeout, emit another ```meofind-tools fence immediately — do not stop to ask the user.
        Otherwise answer now.
        """
    }

    /// 模型打开了 `meofind-tools` 围栏但未给出可解析调用（流截断 / 空围栏 / 前言后卡住）。
    static func incompleteToolsFenceFollowUpInstruction() -> String {
        """
        Your previous assistant reply opened a ```meofind-tools fence but did NOT finish a valid JSON tool call.
        Do one of the following NOW (pick exactly one):
        1) If the user needs current/external info: emit ONE complete ```meofind-tools fence with a valid web_search (or web_fetch) JSON object, then stop. No Chinese/English preamble before the fence.
        2) If no web lookup is needed: answer the user directly in natural language. Do NOT open another empty tools fence.
        Never leave an unclosed fence.
        """
    }
}
