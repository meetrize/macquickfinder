import Foundation
import Testing
@testable import Explorer

struct AIGuidedWorkflowGWP20Tests {
    @Test func advanceModeDefaultsAutomaticAndSyncsPauseFlag() {
        var run = AIGuidedWorkflowRun(phase: .running, advanceMode: .automatic)
        #expect(run.advanceMode == .automatic)
        #expect(!run.pauseAutoContinue)
        #expect(run.shouldAutoAdvanceAfterPass)

        run.setAdvanceMode(.manual)
        #expect(run.advanceMode == .manual)
        #expect(run.pauseAutoContinue)
        #expect(!run.shouldAutoAdvanceAfterPass)
    }

    @Test func enterAwaitingAdvanceSetsPhaseAndTrace() {
        var run = AIGuidedWorkflowRun(phase: .running, advanceMode: .manual)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.notePassed(nodeID: "analyze")
        run.enterAwaitingAdvance(passedNodeID: "analyze")
        #expect(run.phase == .awaitingAdvance)
        #expect(run.awaitingAdvanceNodeID == "analyze")
        #expect(run.traces["analyze"]?.awaitingAdvance == true)
        #expect(run.phase.keepsForcedAcceptance)
        #expect(!run.shouldAutoAdvanceAfterPass)
    }

    @Test func recordUserAmendmentTruncatesAndClearsGateFlag() {
        var run = AIGuidedWorkflowRun(phase: .awaitingAdvance)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.enterAwaitingAdvance(passedNodeID: "analyze")
        let huge = String(repeating: "补", count: AIWorkflowNodeTrace.maxAmendmentChars + 50)
        run.recordUserAmendment(nodeId: "analyze", text: huge)
        let stored = run.traces["analyze"]?.userAmendment ?? ""
        #expect(stored.count <= AIWorkflowNodeTrace.maxAmendmentChars + 2)
        #expect(run.traces["analyze"]?.awaitingAdvance == false)
        #expect(run.traces["analyze"]?.amendedAt != nil)
    }

    @Test func legacyPauseFlagDecodesAsManualAdvanceMode() throws {
        let json = """
        {
          "id": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
          "phase": "running",
          "nodeStatuses": {},
          "traces": {},
          "startedAt": "2026-01-01T00:00:00Z",
          "updatedAt": "2026-01-01T00:00:00Z",
          "pauseAutoContinue": true
        }
        """
        guard let data = json.data(using: .utf8) else {
            Issue.record("utf8")
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let run = try decoder.decode(AIGuidedWorkflowRun.self, from: data)
        #expect(run.advanceMode == .manual)
        #expect(run.pauseAutoContinue)
    }

    @Test func sessionRoundTripsAdvanceModeAndAmendment() throws {
        var run = AIGuidedWorkflowRun(phase: .awaitingAdvance, goalHint: "站", advanceMode: .manual)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "站"),
            source: "builtin"
        )
        run.setAdvanceMode(.manual)
        run.notePassed(nodeID: "analyze")
        run.enterAwaitingAdvance(passedNodeID: "analyze")
        run.recordUserAmendment(nodeId: "analyze", text: "请用中文标题")

        var session = AIChatSession(title: "gwp20")
        session.guidedWorkflowRun = run

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(session)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AIChatSession.self, from: data)
        #expect(decoded.guidedWorkflowRun?.advanceMode == .manual)
        #expect(decoded.guidedWorkflowRun?.phase == .awaitingAdvance)
        #expect(decoded.guidedWorkflowRun?.traces["analyze"]?.userAmendment == "请用中文标题")
    }

    @Test func continuePromptIncludesUserAmendment() {
        var run = AIGuidedWorkflowRun(phase: .running, advanceMode: .manual)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.notePassed(nodeID: "analyze")
        run.recordUserAmendment(nodeId: "analyze", text: "标题改成中文")
        let prompt = AIGuidedWorkflowPromptBuilder.continuePrompt(
            run: run,
            nodeID: "implement",
            preamble: "PRE"
        )
        #expect(prompt.contains("User amendment from previous node"))
        #expect(prompt.contains("标题改成中文"))
    }

    @Test func applyDefinitionPreservesAdvanceMode() {
        var run = AIGuidedWorkflowRun(phase: .planning, advanceMode: .manual)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        #expect(run.advanceMode == .manual)
        #expect(run.pauseAutoContinue)
        #expect(run.awaitingAdvanceNodeID == nil)
    }
}
