import Foundation

/// Light 检索环：执行工具 → 回灌文本，直到无调用或触顶预算。
enum AIToolLoop {
    struct TurnResult: Sendable {
        var assistantDisplayContent: String
        var toolResultsForModel: [String]
        var sources: [AIToolSource]
        var pathTraces: [WebResearchPathTrace]
        var deepPacket: DeepResearchPacket?
        var roundsUsed: Int
        var statusMessage: String?
    }

    @MainActor
    static func runLightRound(
        assistantContent: String,
        sessionMode: WebResearchMode,
        registry: AIToolRegistry,
        web: WebResearchStore,
        onStatus: ((String) -> Void)? = nil
    ) async -> TurnResult {
        let mode = web.effectiveMode(sessionMode)
        guard mode == .light || mode == .deep else {
            return TurnResult(
                assistantDisplayContent: assistantContent,
                toolResultsForModel: [],
                sources: [],
                pathTraces: [],
                deepPacket: nil,
                roundsUsed: 0,
                statusMessage: nil
            )
        }

        var remaining = assistantContent
        var allSources: [AIToolSource] = []
        var allPaths: [WebResearchPathTrace] = []
        var modelChunks: [String] = []
        var deepPacket: DeepResearchPacket?
        var rounds = 0
        let budget = max(1, web.runtime.maxToolRounds)

        while rounds < budget {
            let calls = MeoFindToolsParser.extractCalls(from: remaining)
            guard !calls.isEmpty else { break }

            rounds += 1
            if calls.contains(where: { $0.tool == .webSearch }) {
                onStatus?(L10n.AI.WebResearch.searching)
            } else if calls.contains(where: { $0.tool == .deepResearch }) {
                onStatus?(L10n.AI.WebResearch.deepRunning)
            } else {
                onStatus?(L10n.AI.WebResearch.fetching)
            }

            // 同围栏内多工具并行，缩短串行等待。
            let indexedResults: [(Int, AIToolResult)] = await withTaskGroup(
                of: (Int, AIToolResult).self,
                returning: [(Int, AIToolResult)].self
            ) { group in
                for (index, call) in calls.enumerated() {
                    group.addTask {
                        if Task.isCancelled {
                            return (index, .failure(L10n.AI.WebResearch.disabled))
                        }
                        let result = await registry.invoke(
                            name: call.tool,
                            arguments: call.arguments,
                            sessionMode: sessionMode
                        )
                        return (index, result)
                    }
                }
                var collected: [(Int, AIToolResult)] = []
                for await item in group {
                    collected.append(item)
                }
                return collected.sorted { $0.0 < $1.0 }
            }

            for (index, result) in indexedResults {
                let toolName = calls[index].tool.rawValue
                allSources.append(contentsOf: result.sources)
                if let path = result.pathTrace {
                    allPaths.append(path)
                } else if result.ok || result.errorMessage != nil {
                    // 非级联适配器：仍给一条简略路径，避免 UI 空白
                    allPaths.append(
                        WebResearchPathTrace(
                            tool: toolName,
                            steps: [
                                .init(
                                    layer: .tinySearch,
                                    outcome: result.ok ? .success : .failed,
                                    detail: result.ok ? nil : result.errorMessage
                                ),
                            ]
                        )
                    )
                }
                if let packet = result.deepPacket {
                    deepPacket = packet
                }
                modelChunks.append("Tool \(toolName) result:\n" + result.rawForModel)
            }
            remaining = MeoFindToolsParser.strippingToolFences(from: remaining)
            // 单轮：解析并执行当前助手消息中的全部工具；续写由调用方再打模型。
            break
        }

        return TurnResult(
            assistantDisplayContent: MeoFindToolsParser.strippingToolFences(from: assistantContent),
            toolResultsForModel: modelChunks,
            sources: dedupeSources(allSources),
            pathTraces: allPaths,
            deepPacket: deepPacket,
            roundsUsed: rounds,
            statusMessage: nil
        )
    }

    private static func dedupeSources(_ sources: [AIToolSource]) -> [AIToolSource] {
        var seen = Set<String>()
        var out: [AIToolSource] = []
        for s in sources {
            if seen.insert(s.url).inserted {
                out.append(s)
            }
        }
        return out
    }
}
