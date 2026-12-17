import Testing
@testable import Explorer

struct AIModelPickerMatcherTests {
    @Test func containsTokenMatch() {
        #expect(
            AIModelPickerMatcher.matches(
                providerName: "DeepSeek",
                modelName: "DeepSeek Flash",
                modelID: "deepseek-flash",
                query: "flash deep"
            )
        )
    }

    @Test func subsequenceFuzzyMatch() {
        #expect(
            AIModelPickerMatcher.matches(
                providerName: "OpenAI",
                modelName: "GPT-4.1",
                modelID: "gpt-4.1",
                query: "gpt41"
            )
        )
    }

    @Test func rejectsNonMatch() {
        #expect(
            !AIModelPickerMatcher.matches(
                providerName: "DeepSeek",
                modelName: "DeepSeek Chat",
                modelID: "deepseek-chat",
                query: "claude"
            )
        )
    }
}
