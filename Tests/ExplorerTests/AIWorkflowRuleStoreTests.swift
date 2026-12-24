import Foundation
import Testing
@testable import Explorer

@MainActor
struct AIWorkflowRuleStoreTests {
    private func makeStore() throws -> AIWorkflowRuleStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WFRules-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return AIWorkflowRuleStore(supportDirectory: dir)
    }

    @Test func seedsBuiltinRules() throws {
        let store = try makeStore()
        #expect(store.rules.contains { $0.source == .builtin && $0.taskFamily == "web_local_html" })
        #expect(store.rules.contains { $0.source == .builtin && $0.taskFamily == "local_query" })
    }

    @Test func fingerprintJaccardAndMatch() throws {
        let store = try makeStore()
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "做一个本地 HTML 网页展示页")
        let rule = AIWorkflowRule(
            title: "自定义网页",
            goal: def.goal,
            taskFamily: def.taskFamily,
            tags: ["html", "网页"],
            definition: def,
            source: .user
        )
        _ = store.upsert(rule)

        let matches = store.match(goal: "写一个网页 html 页面", threshold: 0.1)
        #expect(!matches.isEmpty)
        #expect(matches.contains { $0.rule.taskFamily == "web_local_html" })
    }

    @Test func importFromCompletedRun() throws {
        let store = try makeStore()
        var run = AIGuidedWorkflowRun(phase: .completed, goalHint: "demo")
        run.applyDefinition(AIWorkflowBuiltinTemplates.webLocalHTML(goal: "demo"), source: "online")
        for key in run.nodeStatuses.keys {
            run.nodeStatuses[key] = .passed
        }
        run.phase = .completed
        let before = store.rules.count
        let saved = store.importFromRun(run)
        #expect(saved != nil)
        #expect(store.rules.count == before + 1)
        #expect(saved?.source == .learned)
    }

    @Test func cannotDeleteBuiltin() throws {
        let store = try makeStore()
        let builtin = try #require(store.rules.first { $0.source == .builtin })
        store.delete(id: builtin.id)
        #expect(store.rule(id: builtin.id) != nil)
    }

    @Test func snapshotRoundTripImport() throws {
        let store = try makeStore()
        var run = AIGuidedWorkflowRun(phase: .completed)
        run.applyDefinition(AIWorkflowBuiltinTemplates.webLocalHTML(goal: "snap"), source: "online")
        for key in run.nodeStatuses.keys { run.nodeStatuses[key] = .passed }
        run.phase = .completed
        let snap = AIGuidedWorkflowRunSnapshot(from: run)
        store.appendSnapshot(snap)
        #expect(store.successfulSnapshots.contains { $0.id == snap.id })
        let imported = store.importFromSnapshot(snap)
        #expect(imported != nil)
    }

    @Test func matcherRanksFamilyExactHigher() {
        let html = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "html page")
        let a = AIWorkflowRule(
            title: "A",
            goal: "网页 html",
            taskFamily: "web_local_html",
            definition: html,
            source: .user
        )
        let queryNodes = [
            AIWorkflowNode(id: "p", title: "p", kind: .test),
            AIWorkflowNode(id: "d", title: "d", kind: .deliver, dependsOn: ["p"]),
        ]
        let query = AIWorkflowDefinitionParser.normalized(
            AIWorkflowDefinition(
                title: "Q",
                goal: "shell query",
                taskFamily: "local_query",
                nodes: queryNodes
            )
        )
        let b = AIWorkflowRule(
            title: "B",
            goal: "磁盘查询",
            taskFamily: "local_query",
            definition: query,
            source: .user
        )
        let ranked = AIWorkflowRuleMatcher.rank(
            goal: "做一个 html 网页",
            rules: [a, b],
            threshold: 0.05
        )
        #expect(ranked.first?.rule.taskFamily == "web_local_html")
    }
}
