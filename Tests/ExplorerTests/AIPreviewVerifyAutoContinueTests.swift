import XCTest
@testable import Explorer

@MainActor
final class AIPreviewVerifyAutoContinueTests: XCTestCase {
    override func tearDown() {
        AIChatController.shared.resetPreviewVerifyAutoRounds()
        AIChatController.shared.stopStreaming()
        super.tearDown()
    }

    func testAutoVerifyRoundsIncrementThenExhaust() async {
        let chat = AIChatController.shared
        chat.newSession()
        chat.resetPreviewVerifyAutoRounds()
        chat.stopStreaming()

        let summary = """
        [MeoFind open]
        url: http://localhost:8765/
        status: loaded
        --- page ---
        无法读取这个目录
        """

        for expected in 1...AIChatController.maxPreviewVerifyAutoRounds {
            chat.stopStreaming()
            chat.appendActionResultSummary(
                summary,
                relatedAssistantMessageID: nil,
                status: .ok,
                allowAutoVerifyContinue: true
            )
            // 等待自动 continue 的 Task 启动（无供应商时 send 会失败，但不影响计数）。
            try? await Task.sleep(nanoseconds: 80_000_000)
            chat.stopStreaming()
            XCTAssertEqual(chat.previewVerifyAutoRound, expected)
            XCTAssertFalse(chat.didExhaustPreviewVerifyAutoRounds)
        }

        chat.stopStreaming()
        chat.appendActionResultSummary(
            summary,
            relatedAssistantMessageID: nil,
            status: .ok,
            allowAutoVerifyContinue: true
        )
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(chat.previewVerifyAutoRound, AIChatController.maxPreviewVerifyAutoRounds)
        XCTAssertTrue(chat.didExhaustPreviewVerifyAutoRounds)
    }

    func testMutateSuccessResetsAutoVerifyRounds() async {
        let chat = AIChatController.shared
        chat.newSession()
        chat.resetPreviewVerifyAutoRounds()
        chat.stopStreaming()

        chat.appendActionResultSummary(
            """
            [MeoFind open]
            url: http://localhost/
            status: loaded
            --- page ---
            无法读取这个目录
            """,
            relatedAssistantMessageID: nil,
            status: .ok,
            allowAutoVerifyContinue: true
        )
        try? await Task.sleep(nanoseconds: 80_000_000)
        chat.stopStreaming()
        XCTAssertEqual(chat.previewVerifyAutoRound, 1)

        chat.appendActionResultSummary(
            """
            [MeoFind write]
            写入 ok.txt （12 字节）
            status: ok
            """,
            relatedAssistantMessageID: nil,
            status: .ok,
            allowAutoVerifyContinue: true
        )

        XCTAssertEqual(chat.previewVerifyAutoRound, 0)
        XCTAssertFalse(chat.didExhaustPreviewVerifyAutoRounds)
    }

    func testObservationalShellSuccessAutoSynthesizeIncrementsRound() async {
        let chat = AIChatController.shared
        chat.newSession()
        chat.resetPreviewVerifyAutoRounds()
        chat.stopStreaming()

        chat.appendActionResultSummary(
            """
            [MeoFind shell]
            $ df -h /
            exit: 0
            --- output ---
            Filesystem Size Used Avail Capacity Mounted on
            /dev/disk3s1s1 228Gi 13Gi 107Gi 11% /
            """,
            relatedAssistantMessageID: nil,
            status: .ok,
            allowAutoVerifyContinue: true
        )
        try? await Task.sleep(nanoseconds: 80_000_000)
        chat.stopStreaming()

        XCTAssertEqual(chat.previewVerifyAutoRound, 1)
        XCTAssertFalse(chat.didExhaustPreviewVerifyAutoRounds)
    }
}
