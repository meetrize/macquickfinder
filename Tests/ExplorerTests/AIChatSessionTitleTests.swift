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

    @Test func prefersDisplayPromptForTitle() {
        let message = AIChatMessage(
            role: .user,
            content: """
            [MeoFind 工作区]
            当前目录 cwd：/tmp/demo
            选中：（无）
            协议说明很长……

            [MeoFind 任务模式：对话]

            帮我写个扫雷
            """,
            displayPrompt: "帮我写个扫雷",
            contextMeta: AIMessageContextMeta(
                cwd: "/tmp/demo",
                selectedSummary: "（无）",
                modeTitle: "对话"
            )
        )
        #expect(message.visiblePrompt == "帮我写个扫雷")
        #expect(AIChatSession.makeAutoTitle(from: message) == "帮我写个扫雷")
        #expect(message.showsInjectedContextDisclosure)
    }

    @Test func stripsFullWorkspaceBlockForLegacyMessages() {
        let content = """
        [MeoFind 工作区]
        当前目录 cwd：/Volumes/SSD4T/pro/Minesweeper
        选中：（无）
        你可以在此 cwd 下创建/修改文件。当用户要求创建或改文件时，请输出 ```meofind-actions``` JSON 代码块。

        [MeoFind 任务模式：对话]

        帮我在当前目录创建一个网页版的扫雷游戏并运行
        """
        let prompt = AIChatMessage.stripInjectedContext(from: content)
        #expect(prompt == "帮我在当前目录创建一个网页版的扫雷游戏并运行")
        #expect(!prompt.contains("cwd"))
        #expect(!prompt.contains("meofind-actions"))
    }
}
