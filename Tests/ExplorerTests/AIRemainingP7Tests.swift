import Foundation
import Testing
@testable import Explorer

struct AIRemainingP7Tests {
    @Test func extractsShellAndPythonBlocks() {
        let md = """
        可以用：

        ```bash
        echo hello
        mv a b
        ```

        以及：

        ```python
        print(1)
        ```
        """
        let blocks = AIScriptBlockExtractor.extract(from: md)
        #expect(blocks.count == 2)
        #expect(blocks[0].scriptType == .shell)
        #expect(blocks[0].code.contains("echo hello"))
        #expect(blocks[1].scriptType == .python3)
    }

    @Test func privacyDetectsSensitiveKeywords() {
        #expect(AIPrivacyGuard.shouldWarn(paths: ["/Users/x/Documents/工资单.xlsx"]))
        #expect(!AIPrivacyGuard.shouldWarn(paths: ["/Users/x/Photos/vacation.jpg"]))
    }

    @MainActor
    @Test func usageStoreAccumulates() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ai-usage-\(UUID().uuidString).json")
        let store = AIUsageStore(storageURL: url)
        store.record(providerName: "DeepSeek", modelID: "deepseek-chat", promptChars: 40, completionChars: 80)
        store.record(providerName: "DeepSeek", modelID: "deepseek-chat", promptChars: 10, completionChars: 20)
        #expect(store.totalRequests == 2)
        #expect(store.entries.count == 1)
        #expect(store.entries[0].estimatedTokens > 0)
        store.reset()
        #expect(store.totalRequests == 0)
    }
}
