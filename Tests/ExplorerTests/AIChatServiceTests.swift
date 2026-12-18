import Foundation
import Testing
@testable import Explorer

struct AIProviderHTTPErrorPresenterTests {
    @Test func mapsModelDisabledWithoutRawJSON() {
        let body = #"{"error":{"message":"Model is disabled: deepseek-v3 (request_id: chatcmpl-abc)","type":"invalid_request_error","code":"model_disabled"}}"#
        let message = AIProviderHTTPErrorPresenter.userMessage(status: 400, body: body)
        #expect(message.contains("deepseek-v3"))
        #expect(!message.contains("HTTP 400"))
        #expect(!message.contains("request_id"))
        #expect(!message.contains("{\"error\""))
    }

    @Test func mapsFreeModelRateLimit() {
        let body = #"{"error":{"message":"Too many requests for this free model (request_id: chatcmpl-xyz)","type":"rate_limit_exceeded_error","code":"free_rate_limit"}}"#
        let message = AIProviderHTTPErrorPresenter.userMessage(status: 429, body: body)
        #expect(message == L10n.AI.Chat.errorRateLimitFree)
        #expect(!message.contains("HTTP 429"))
        #expect(!message.contains("{"))
    }

    @Test func mapsGenericRateLimitByStatus() {
        let message = AIProviderHTTPErrorPresenter.userMessage(status: 429, body: "")
        #expect(message == L10n.AI.Chat.errorRateLimit)
    }

    @Test func mapsRetiredModel() {
        let body = #"{"error":{"message":"Model glm-4.5 has been retired on 2026-07-02 and is no longer available."}}"#
        let message = AIProviderHTTPErrorPresenter.userMessage(status: 502, body: body)
        #expect(message.contains("glm-4.5"))
        #expect(!message.contains("HTTP 502"))
    }

    @Test func fallsBackToFriendlyHTTPWithoutBody() {
        let message = AIProviderHTTPErrorPresenter.userMessage(status: 418, body: "")
        #expect(message == L10n.AI.Chat.errorHTTP(418))
        #expect(message != "HTTP 418")
        #expect(!message.contains("{"))
    }
}

struct AIChatServiceTests {
    @Test func openAIStreamParserReadsDeltaContent() {
        let payload = #"{"choices":[{"delta":{"content":"Hello"}}]}"#
        #expect(AIOpenAIStreamParser.contentDelta(fromSSEData: payload) == "Hello")
        #expect(AIOpenAIStreamParser.contentDelta(fromSSEData: "[DONE]") == nil)
    }

    @Test func httpStatusErrorUsesFriendlyPresenter() {
        let body = #"{"error":{"message":"Model is disabled: deepseek-v3","code":"model_disabled"}}"#
        let error = AIChatServiceError.httpStatus(400, body)
        #expect(error.errorDescription == AIProviderHTTPErrorPresenter.userMessage(status: 400, body: body))
    }

    @Test func openAIStreamParserReadsReasoningContent() {
        let payload = #"{"choices":[{"delta":{"reasoning_content":"先分析需求"}}]}"#
        let delta = AIOpenAIStreamParser.delta(fromSSEData: payload)
        #expect(delta?.reasoning == "先分析需求")
        #expect(delta?.content.isEmpty == true)
    }

    @Test func anthropicStreamParserReadsTextDelta() {
        let payload = #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}"#
        #expect(AIAnthropicStreamParser.textDelta(fromSSEData: payload) == "Hi")
        let other = #"{"type":"message_start"}"#
        #expect(AIAnthropicStreamParser.textDelta(fromSSEData: other) == nil)
    }

    @Test func anthropicStreamParserReadsThinkingDelta() {
        let payload = #"{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"hmm"}}"#
        let delta = AIAnthropicStreamParser.delta(fromSSEData: payload)
        #expect(delta?.reasoning == "hmm")
        #expect(delta?.content.isEmpty == true)
    }
}

struct AIThinkingExtractorTests {
    @Test func splitsClosedThinkFence() {
        let split = AIThinkingExtractor.split("<think>plan</think>\n答案")
        #expect(split.hasThinkingFence)
        #expect(split.thinking == "plan")
        #expect(split.answer == "答案")
    }

    @Test func openFenceTreatsRemainderAsThinking() {
        let split = AIThinkingExtractor.split("<think>还在想")
        #expect(split.hasThinkingFence)
        #expect(split.thinking == "还在想")
        #expect(split.answer.isEmpty)
    }

    @Test func capsPreviewToTail() {
        let long = String(repeating: "a", count: 3_000)
        let capped = AIThinkingExtractor.clippedTail(long)
        #expect(capped.count == AIThinkingExtractor.maxPreviewCharacters)
        #expect(capped.hasSuffix("aaa"))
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
