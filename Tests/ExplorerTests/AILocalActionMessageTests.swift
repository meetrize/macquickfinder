import Foundation
import Testing
@testable import Explorer

struct AILocalActionMessageTests {
    @Test func encodesAndDecodesLocalActionFields() throws {
        let assistantID = UUID()
        let message = AIChatMessage(
            role: .localAction,
            content: "[MeoFind action results]\nstatus: ok",
            displayPrompt: "summary",
            relatedAssistantMessageID: assistantID,
            localActionStatus: .ok
        )
        let data = try JSONEncoder().encode(message)
        let decoded = try JSONDecoder().decode(AIChatMessage.self, from: data)
        #expect(decoded.role == .localAction)
        #expect(decoded.relatedAssistantMessageID == assistantID)
        #expect(decoded.localActionStatus == .ok)
        #expect(decoded.content.contains("status: ok"))
    }

    @Test func decodesLegacyMessageWithoutLocalActionFields() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "role": "user",
          "content": "hello",
          "createdAt": 0
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(AIChatMessage.self, from: json)
        #expect(decoded.role == .user)
        #expect(decoded.relatedAssistantMessageID == nil)
        #expect(decoded.localActionStatus == nil)
    }

    @Test func asRequestMessageMapsLocalActionToUser() {
        let message = AIChatMessage(
            role: .localAction,
            content: "[MeoFind local]\nexit 1",
            localActionStatus: .failed
        )
        let wire = message.asRequestMessage()
        #expect(wire.role == .user)
        #expect(wire.content == message.content)
    }

    @Test func displayTitleIgnoresLocalActionMessages() {
        var session = AIChatSession(title: "")
        session.messages = [
            AIChatMessage(role: .localAction, content: "[MeoFind 动作结果]\nbad title"),
            AIChatMessage(role: .user, content: "帮我做动画网页", displayPrompt: "帮我做动画网页"),
            AIChatMessage(role: .assistant, content: "好的"),
        ]
        #expect(session.displayTitle.contains("动画") || session.displayTitle == "帮我做动画网页")
        #expect(!session.displayTitle.contains("MeoFind"))
    }

    @Test func localActionStatusFromSuggestions() {
        let applied = AIFileActionSuggestion(op: .write, path: "a.py", content: "x", status: .applied)
        let failed = AIFileActionSuggestion(op: .shell, content: "false", status: .failed("boom"))
        let skipped = AIFileActionSuggestion(op: .write, path: "b.py", content: "y", status: .skipped)
        #expect(AIActionApplier.localActionStatus(from: [applied]) == .ok)
        #expect(AIActionApplier.localActionStatus(from: [failed]) == .failed)
        #expect(AIActionApplier.localActionStatus(from: [skipped]) == .skipped)
        #expect(AIActionApplier.localActionStatus(from: [applied, failed]) == .mixed)
    }
}
