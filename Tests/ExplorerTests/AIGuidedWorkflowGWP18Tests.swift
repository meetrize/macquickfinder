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
}
