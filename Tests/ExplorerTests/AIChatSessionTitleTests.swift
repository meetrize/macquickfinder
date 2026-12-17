import Foundation
import Testing
@testable import Explorer

struct AIChatSessionTitleTests {
    @Test func stripsAttachmentMetadataAndModeHint() {
        let content = """
        [MeoFind 任务模式：分析]

        📎 城市.xlsx
        path: /Users/meetrice/Desktop/城市.xlsx
        size: 12 KB
        type: xlsx

        ---

        请总结这个表格
        """
        let message = AIChatMessage(
            role: .user,
            content: content,
            attachmentNames: ["城市.xlsx"]
        )
        let title = AIChatSession.makeAutoTitle(from: message)
        #expect(title == "请总结这个表格")
        #expect(!title.contains("path:"))
        #expect(!title.contains("城市.xlsx"))
    }

    @Test func fallsBackToAttachmentNamesWhenPromptEmpty() {
        let message = AIChatMessage(
            role: .user,
            content: """
            📎 report.xlsx
            path: /tmp/report.xlsx
            """,
            attachmentNames: ["report.xlsx"]
        )
        #expect(AIChatSession.makeAutoTitle(from: message) == "report.xlsx")
    }
}
