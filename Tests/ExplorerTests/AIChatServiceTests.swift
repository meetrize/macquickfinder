import Foundation
import Testing
@testable import Explorer

struct AIChatServiceTests {
    @Test func openAIStreamParserReadsDeltaContent() {
        let payload = #"{"choices":[{"delta":{"content":"Hello"}}]}"#
        #expect(AIOpenAIStreamParser.contentDelta(fromSSEData: payload) == "Hello")
        #expect(AIOpenAIStreamParser.contentDelta(fromSSEData: "[DONE]") == nil)
    }

    @Test func anthropicStreamParserReadsTextDelta() {
        let payload = #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}"#
        #expect(AIAnthropicStreamParser.textDelta(fromSSEData: payload) == "Hi")
        let other = #"{"type":"message_start"}"#
        #expect(AIAnthropicStreamParser.textDelta(fromSSEData: other) == nil)
    }
}

@MainActor
struct AISessionStoreTests {
    private func makeStore() -> AISessionStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AISessionStoreTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("ai-sessions.json")
        return AISessionStore(storageURL: url)
    }

    @Test func createAppendAndPersistRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AISessionStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("ai-sessions.json")

        let store = AISessionStore(storageURL: url)
        let session = store.createSession()
        store.appendMessage(AIChatMessage(role: .user, content: "ping"), to: session.id)
        store.appendMessage(AIChatMessage(role: .assistant, content: "pong"), to: session.id)
        #expect(store.session(id: session.id)?.messages.count == 2)

        let reloaded = AISessionStore(storageURL: url)
        #expect(reloaded.sessions.count == 1)
        #expect(reloaded.sessions[0].messages.map(\.content) == ["ping", "pong"])
    }

    @Test func updateMessageContent() {
        let store = makeStore()
        let session = store.createSession()
        let message = AIChatMessage(role: .assistant, content: "")
        store.appendMessage(message, to: session.id)
        store.updateMessage(id: message.id, in: session.id, content: "partial")
        #expect(store.session(id: session.id)?.messages.first?.content == "partial")
    }
}
