import AppKit
import XCTest
@testable import Explorer

final class AITaskAcceptanceVisionTests: XCTestCase {
    func testHTMLFileURLFromOpenBlock() {
        let sample = """
        [MeoFind open]
        url: /tmp/chart.html
        status: opened_in_preview
        /tmp/chart.html
        --- page ---
        hello
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        // 文件未必存在：解析路径逻辑仍应给出 file URL 候选；不存在则返回 nil。
        // 用临时真实文件验证正向路径。
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tap-vision-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("k.html")
        try? "<html><body>ok</body></html>".write(to: file, atomically: true, encoding: .utf8)

        let realSample = """
        [MeoFind open]
        url: \(file.path)
        status: opened_in_preview
        --- page ---
        ok
        """
        let realParsed = AILocalActionResultParser.parse(content: realSample, messageStatus: .ok)
        XCTAssertEqual(AITaskAcceptanceVision.htmlFileURL(from: realParsed)?.path, file.path)

        // http open 不应当作本地 HTML
        let http = AILocalActionResultParser.parse(
            content: """
            [MeoFind open]
            url: https://example.com/a.html
            status: opened_in_preview
            """,
            messageStatus: .ok
        )
        XCTAssertNil(AITaskAcceptanceVision.htmlFileURL(from: http))
        _ = parsed
    }

    func testEncodeSnapshotProducesJPEGUnderLimit() {
        let image = NSImage(size: NSSize(width: 320, height: 240), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }

        let encoded = AITaskAcceptanceVision.encodeSnapshot(image)
        XCTAssertNotNil(encoded)
        XCTAssertEqual(encoded?.mimeType, "image/jpeg")
        XCTAssertLessThanOrEqual(encoded?.data.count ?? Int.max, AIAttachmentLimits.maxImageBytes)
        XCTAssertGreaterThan(encoded?.data.count ?? 0, 0)
    }

    func testJudgePromptStillParsesWithVisionNoise() {
        let raw = """
        Looking at the chart image…
        {"status":"complete","missing":[],"reason":"candles visible"}
        """
        let verdict = AITaskAcceptanceJudge.parseJSON(raw)
        guard case .complete(let reason) = verdict else {
            return XCTFail("expected complete")
        }
        XCTAssertEqual(reason, "candles visible")
    }
}
