import Foundation
import Testing
@testable import Explorer

struct AIGuidedWorkflowGWP16Tests {
    @Test func applyDefinitionSeedsGateTraces() {
        var run = AIGuidedWorkflowRun(phase: .planning)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页"),
            source: "builtin"
        )
        #expect(run.traces["accept"] != nil)
        #expect(run.traces["accept"]?.checkIds.contains("html_href_signal") == true)
        #expect(run.traces["accept"]?.rubric?.isEmpty == false)
    }

    @Test func acceptPassRecordsCheckTraces() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页静态站"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.nodeStatuses["preview"] = .passed
        run.unlockReadyNodes()
        run.currentNodeID = "accept"
        run.nodeStatuses["accept"] = .ready

        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        <a href="about.html">About</a> <a href="gallery.html">Gallery</a>
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        _ = AIWorkflowNodeEvaluator.apply(parsed: parsed, to: &run)

        let trace = run.traces["accept"]
        #expect(trace?.lastCheckResults.isEmpty == false)
        #expect(trace?.lastCheckResults.contains(where: { $0.verdict == "passed" }) == true)
        #expect(trace?.lastEvidenceExcerpt?.contains("about.html") == true)
        #expect(run.nodeStatuses["accept"] == .passed)
    }

    @Test func judgeMissingWritesTraceReason() {
        var run = AIGuidedWorkflowRun(phase: .verifying)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.currentNodeID = "accept"
        run.nodeStatuses["accept"] = .verifying
        AIWorkflowNodeEvaluator.applyJudgeMissing(on: &run, reason: "缺少互链证据")
        #expect(run.traces["accept"]?.lastJudgeStatus == "missing")
        #expect(run.traces["accept"]?.lastJudgeReason == "缺少互链证据")
        #expect(run.nodeStatuses["accept"] == .failed)
    }

    @Test func wirePromptTruncatedInTrace() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        let huge = String(repeating: "x", count: AIWorkflowNodeTrace.maxPromptChars + 200)
        run.recordWirePrompt(nodeId: "implement", prompt: huge)
        let stored = run.traces["implement"]?.lastWirePrompt ?? ""
        #expect(stored.count <= AIWorkflowNodeTrace.maxPromptChars + 2)
        #expect(stored.hasSuffix("…"))
    }

    @Test func snapshotIncludesTraceSummaries() {
        var run = AIGuidedWorkflowRun(phase: .completed)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.recordJudge(nodeId: "accept", status: "complete", reason: "ok")
        let snap = AIGuidedWorkflowRunSnapshot(from: run, sessionID: nil)
        #expect(snap.traceSummaries["accept"]?.lastJudgeStatus == "complete")
        #expect(snap.traceSummaries["accept"]?.lastJudgeReason == "ok")
    }
}
