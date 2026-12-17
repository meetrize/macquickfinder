import XCTest
@testable import Explorer

final class AILocalActionResultParserTests: XCTestCase {
    func testParsesWriteShellOpenSample() {
        let sample = """
        [MeoFind 动作结果]

        [MeoFind write]
        写入 filelist.py （9638 字节）
        status: ok

        [MeoFind shell]
        $ cd /Volumes/SSD4T/pro/fileman && (python3 filelist.py > /tmp/filelist.log 2>&1 &) ; sleep 1 ; cat /tmp/filelist.log
        exit: 0
        --- output ---
        fileman $ cd /Volumes/SSD4T/pro/fileman && (python3 filelist.py > /tmp/filelist.log 2>&1 &) ; sleep 1 ; cat /tmp/filelist.log\t✓
        启动失败（端口 8765 可能已被占用）: [Errno 48] Address already in use

        [MeoFind open]
        url: http://localhost:8765/
        status: loaded
        title: localhost
        final: http://localhost:8765/
        """

        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertEqual(parsed.blocks.count, 3)
        XCTAssertEqual(parsed.blocks[0].kind, .write)
        XCTAssertEqual(parsed.blocks[0].outcome, .ok)
        XCTAssertEqual(parsed.blocks[0].path, "filelist.py")
        XCTAssertEqual(parsed.blocks[0].byteCount, 9638)

        XCTAssertEqual(parsed.blocks[1].kind, .shell)
        XCTAssertEqual(parsed.blocks[1].exitCode, 0)
        XCTAssertEqual(parsed.blocks[1].outcome, .needsAttention)
        XCTAssertTrue(parsed.blocks[1].attentionReason?.contains("启动失败") == true
            || parsed.blocks[1].attentionReason?.contains("Address already in use") == true)

        XCTAssertEqual(parsed.blocks[2].kind, .open)
        XCTAssertEqual(parsed.blocks[2].outcome, .ok)
        XCTAssertEqual(parsed.blocks[2].url, "http://localhost:8765/")
        XCTAssertEqual(parsed.blocks[2].pageTitle, "localhost")

        XCTAssertTrue(parsed.needsAIIntervention)
    }

    func testShellNonZeroExitIsFailed() {
        let sample = """
        [MeoFind shell]
        $ false
        exit: 1
        --- output ---
        boom
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .failed)
        XCTAssertEqual(parsed.blocks.first?.outcome, .failed)
        XCTAssertTrue(parsed.needsAIIntervention)
    }

    func testOkWithoutAttentionDoesNotNeedIntervention() {
        let sample = """
        [MeoFind write]
        写入 ok.txt （12 字节）
        status: ok
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertFalse(parsed.needsAIIntervention)
        XCTAssertEqual(parsed.blocks.first?.outcome, .ok)
    }

    func testAttentionHeuristicPortInUse() {
        let hit = AILocalActionResultParser.firstAttentionLine(
            in: "Error: port 8080 is already in use"
        )
        XCTAssertNotNil(hit)
    }

    func testOpenPageTextUnableToReadNeedsAttention() {
        let sample = """
        [MeoFind open]
        url: http://localhost:8765/
        status: loaded
        title: 文件列表
        final: http://localhost:8765/
        --- page ---
        文件列表
        浅色主题 · 本地工作区浏览
        无法读取这个目录
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertEqual(parsed.blocks.count, 1)
        XCTAssertEqual(parsed.blocks[0].kind, .open)
        XCTAssertEqual(parsed.blocks[0].outcome, .needsAttention)
        XCTAssertTrue(parsed.blocks[0].pageText?.contains("无法读取这个目录") == true)
        XCTAssertTrue(parsed.blocks[0].attentionReason?.contains("无法读取这个目录") == true)
        XCTAssertTrue(parsed.needsAIIntervention)
    }

    func testOpenLoadedHealthyPageDoesNotNeedAttention() {
        let sample = """
        [MeoFind open]
        url: http://localhost:8765/
        status: loaded
        title: 文件列表
        --- page ---
        名称
        size.txt
        12 B
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertEqual(parsed.blocks[0].outcome, .ok)
        XCTAssertFalse(parsed.needsAIIntervention)
    }

    @MainActor
    func testClipPageTextTruncates() {
        let long = String(repeating: "a", count: AIURLPreviewController.pageTextMaxChars + 50)
        let clipped = AIURLPreviewController.clipPageText(long)
        XCTAssertTrue(clipped.contains("more chars"))
        XCTAssertLessThan(clipped.count, long.count)
    }
}
