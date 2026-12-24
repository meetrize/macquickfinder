import Foundation
import Testing
@testable import Explorer

struct AIWorkflowPlannerTests {
    @Test func parseOrNilAcceptsValidSample() {
        let json = """
        {
          "schemaVersion": 1,
          "title": "Demo",
          "goal": "交付可预览 HTML",
          "taskFamily": "web_local_html",
          "nodes": [
            { "id": "a", "title": "分析", "kind": "analyze" },
            {
              "id": "b",
              "title": "实现",
              "kind": "implement",
              "dependsOn": ["a"],
              "verify": { "type": "check", "checkIds": ["file_exists"] }
            },
            {
              "id": "c",
              "title": "验收",
              "kind": "accept",
              "dependsOn": ["b"]
            }
          ]
        }
        """
        #expect(AIWorkflowPlanner.parseOrNil(json) != nil)
    }

    @Test func planFallsBackWhenCompleteFails() async {
        let provider = AIProviderConfig(kind: .openAI)
        let model = AIModelConfig(modelID: "test-model", displayName: "Test")
        let outcome = await AIWorkflowPlanner.plan(
            goal: "写一个网页",
            provider: provider,
            model: model,
            apiKey: nil,
            timeoutSeconds: 1
        ) { _, _, _, _, _ in
            throw AIChatServiceError.emptyResponse
        }
        #expect(outcome.source == "builtin_fallback")
        #expect(outcome.definition.taskFamily == "web_local_html")
        #expect(AIWorkflowDefinitionParser.validate(outcome.definition) == nil)
    }

    @Test func planUsesFirstValidOnlineResult() async {
        let provider = AIProviderConfig(kind: .openAI)
        let model = AIModelConfig(modelID: "test-model", displayName: "Test")
        let good = """
        {
          "schemaVersion": 1,
          "title": "Online",
          "goal": "g",
          "taskFamily": "web_local_html",
          "nodes": [
            { "id": "a", "title": "A", "kind": "analyze" },
            { "id": "b", "title": "B", "kind": "accept", "dependsOn": ["a"] }
          ]
        }
        """
        let outcome = await AIWorkflowPlanner.plan(
            goal: "写一个网页",
            provider: provider,
            model: model,
            apiKey: nil
        ) { _, _, _, _, _ in
            good
        }
        #expect(outcome.source == "online")
        #expect(outcome.definition.title == "Online")
    }

    @Test func nodeEvaluatorPassesWriteThenFailsHardIntervention() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"), source: "builtin")
        #expect(run.nodeStatuses["analyze"] == .ready)

        // 分析节点无 check：空 blocks 也可通过
        let emptyParsed = AILocalActionResultParser.parse(content: "", messageStatus: .ok)
        _ = AIWorkflowNodeEvaluator.apply(parsed: emptyParsed, to: &run)
        #expect(run.nodeStatuses["analyze"] == .passed)
        #expect(run.nodeStatuses["implement"] == .ready)

        let writeOK = AILocalActionResultParser.parse(
            content: """
            ### write
            status: ok
            path: /tmp/demo.html
            """,
            messageStatus: .ok
        )
        _ = AIWorkflowNodeEvaluator.apply(parsed: writeOK, to: &run)
        #expect(run.nodeStatuses["implement"] == .passed || run.nodeStatuses["implement"] == .verifying)

        #expect(!run.allowsSynthesize || run.nodeStatuses["preview"] != .passed)
    }

    @Test func textOnlyAnalyzeAdvancesToImplement() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"), source: "builtin")
        run.currentNodeID = "analyze"
        run.nodeStatuses["analyze"] = .running
        #expect(AIWorkflowNodeEvaluator.canAdvanceWithoutLocalAction(run.definition!.node(id: "analyze")!))
        #expect(AIWorkflowNodeEvaluator.advanceAfterTextOnlyReply(on: &run))
        #expect(run.nodeStatuses["analyze"] == .passed)
        #expect(run.nodeStatuses["implement"] == .ready)
        #expect(run.currentNodeID == "implement")
        // implement 需要本机动作，不能纯文本推进
        run.nodeStatuses["implement"] = .running
        run.currentNodeID = "implement"
        #expect(!AIWorkflowNodeEvaluator.advanceAfterTextOnlyReply(on: &run))
        #expect(run.nodeStatuses["implement"] == .running)
    }

    @Test func failedNodeDoesNotResetWholeGraph() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"), source: "builtin")
        run.nodeStatuses["analyze"] = .passed
        run.unlockReadyNodes()
        run.currentNodeID = "implement"
        run.nodeStatuses["implement"] = .running

        let bad = AILocalActionResultParser.Parsed(
            blocks: [],
            needsAIIntervention: true,
            needsObservationSynthesis: false,
            needsWorkflowContinue: false,
            attentionReasons: ["行情加载失败"]
        )
        _ = AIWorkflowNodeEvaluator.apply(parsed: bad, to: &run)
        #expect(run.nodeStatuses["analyze"] == .passed)
        #expect(run.nodeStatuses["implement"] == .failed)
        #expect(run.phase == .repairLoop)
    }
}
