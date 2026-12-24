import Foundation
import Testing
@testable import Explorer

struct AIGuidedWorkflowGWP18Tests {
    @Test func forcePassUnlocksDownstream() {
        var run = AIGuidedWorkflowRun(phase: .repairLoop)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.nodeStatuses["preview"] = .passed
        run.nodeStatuses["accept"] = .failed
        run.currentNodeID = "accept"
        run.recordJudge(nodeId: "accept", status: "missing", reason: "x")

        run.nodeStatuses["accept"] = .passed
        run.recordForcePassed(nodeId: "accept")
        run.unlockReadyNodes()
        #expect(run.traces["accept"]?.forcePassed == true)
        #expect(run.allRequiredSatisfied)
    }

    @Test func downstreamResetLeavesUpstreamPassed() {
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g")
        let downstream = Set(
            def.nodes.filter { $0.dependsOn.contains("implement") }.map(\.id)
        )
        // preview depends on implement; accept depends on preview → both downstream of implement via BFS from controller helper
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(def, source: "builtin")
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .failed
        run.nodeStatuses["preview"] = .blocked
        run.nodeStatuses["accept"] = .blocked

        // Simulate rerun of implement: reset self + downstream
        run.nodeStatuses["implement"] = .ready
        for id in ["preview", "accept"] {
            run.nodeStatuses[id] = .pending
        }
        run.unlockReadyNodes()
        #expect(run.nodeStatuses["analyze"] == .passed)
        #expect(run.nodeStatuses["implement"] == .ready)
        #expect(downstream.contains("preview"))
    }

    @Test func pauseFlagSurvivesDefinitionApplyOnlyResetOnNewDefinition() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.pauseAutoContinue = true
        #expect(run.pauseAutoContinue)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g2"),
            source: "builtin"
        )
        #expect(!run.pauseAutoContinue)
    }

    @Test func unlockReadyNodesUnblocksDownstreamAfterUpstreamRepaired() {
        var run = AIGuidedWorkflowRun(phase: .repairLoop)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.nodeStatuses["preview"] = .failed
        run.nodeStatuses["accept"] = .blocked
        run.phase = .repairLoop

        // 预览后来修好通过：必须解冻验收节点，不能一直 blocked。
        run.nodeStatuses["preview"] = .passed
        run.phase = .running
        run.unlockReadyNodes()
        #expect(run.nodeStatuses["accept"] == .ready)
        #expect(run.firstReadyNodeID == "accept")
    }

    @Test func previewPassAfterFailUnblocksAcceptViaEvaluator() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.nodeStatuses["preview"] = .failed
        run.nodeStatuses["accept"] = .blocked
        run.currentNodeID = "preview"
        run.phase = .repairLoop

        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        Home
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        _ = AIWorkflowNodeEvaluator.apply(parsed: parsed, to: &run)
        #expect(run.nodeStatuses["preview"] == .passed)
        #expect(run.nodeStatuses["accept"] == .ready)
        #expect(run.currentNodeID == "accept")
    }
}
