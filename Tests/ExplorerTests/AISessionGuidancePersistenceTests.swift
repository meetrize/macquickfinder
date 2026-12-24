import Foundation
import Testing
@testable import Explorer

struct AISessionGuidancePersistenceTests {
    @Test func sessionRoundTripsGuidedWorkflowRun() throws {
        var run = AIGuidedWorkflowRun(phase: .completed, goalHint: "三页站")
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页站"),
            source: "builtin"
        )
        run.nodeStatuses["accept"] = .passed

        var session = AIChatSession(title: "demo")
        session.guidedWorkflowRun = run
        session.acceptancePlan = AIWorkflowTAPProjector.makePlan(
            from: run.definition!,
            nodeStatuses: run.nodeStatuses,
            maxRounds: 8,
            currentNodeID: "accept"
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(session)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AIChatSession.self, from: data)
        #expect(decoded.guidedWorkflowRun?.id == run.id)
        #expect(decoded.guidedWorkflowRun?.phase == .completed)
        #expect(decoded.guidedWorkflowRun?.definition?.nodes.isEmpty == false)
        #expect(decoded.acceptancePlan?.goal == "三页站")
    }

    @Test func legacySessionWithoutGuidanceStillDecodes() throws {
        let json = """
        {
          "id": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
          "title": "old",
          "createdAt": "2026-01-01T00:00:00Z",
          "updatedAt": "2026-01-01T00:00:00Z",
          "sourceTag": "interactive",
          "pinned": false,
          "messages": []
        }
        """
        guard let data = json.data(using: .utf8) else {
            Issue.record("utf8")
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let session = try decoder.decode(AIChatSession.self, from: data)
        #expect(session.guidedWorkflowRun == nil)
        #expect(session.acceptancePlan == nil)
        #expect(session.title == "old")
    }
}
