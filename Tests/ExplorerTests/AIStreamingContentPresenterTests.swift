import XCTest
@testable import Explorer

final class AIStreamingContentPresenterTests: XCTestCase {
    func testSplitsProseAndIncompleteMeofindActions() {
        let content = """
        我来做一个动画网页。

        ```meofind-actions
        [{"op":"write","path":"pencil-circle.html","content":"<!DOCTYPE html>\\n<html>\\n<body>hi
        """
        let segments = AIStreamingContentPresenter.segments(from: content)
        XCTAssertEqual(segments.count, 2)
        guard case .markdown(let prose) = segments[0] else {
            return XCTFail("expected markdown")
        }
        XCTAssertTrue(prose.contains("动画"))
        guard case .meofindActions(let body, let complete) = segments[1] else {
            return XCTFail("expected meofind actions")
        }
        XCTAssertFalse(complete)
        XCTAssertTrue(body.contains("pencil-circle.html"))
    }

    func testPartialDraftUnescapesNewlines() {
        let body = #"[{"op":"write","path":"a.html","content":"line1\nline2\nline3"#
        let drafts = AIStreamingContentPresenter.actionDrafts(from: body)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts[0].op, .write)
        XCTAssertEqual(drafts[0].path, "a.html")
        XCTAssertTrue(drafts[0].contentPreview.contains("line1\nline2"))
        XCTAssertFalse(drafts[0].contentPreview.contains("\\n"))
        XCTAssertFalse(drafts[0].isParsedComplete)
    }

    func testCompleteFenceParsesFully() {
        let content = """
        ok

        ```meofind-actions
        [{"op":"shell","content":"echo hi"}]
        ```
        """
        let segments = AIStreamingContentPresenter.segments(from: content)
        XCTAssertEqual(segments.count, 2)
        guard case .meofindActions(let body, true) = segments[1] else {
            return XCTFail("expected complete actions")
        }
        let drafts = AIStreamingContentPresenter.actionDrafts(from: body)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts[0].op, .shell)
        XCTAssertTrue(drafts[0].isParsedComplete)
    }

    func testMeofindToolsFenceBecomesFriendlySegment() {
        let content = """
        我来查一下。

        ```meofind-tools
        {"tool":"web_search","args":{"query":"招商银行 600036 最新股价"}}
        ```
        """
        let segments = AIStreamingContentPresenter.segments(from: content)
        XCTAssertEqual(segments.count, 2)
        guard case .meofindTools(let body, true) = segments[1] else {
            return XCTFail("expected meofind tools")
        }
        let drafts = AIStreamingContentPresenter.toolDrafts(from: body)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts[0].tool, .webSearch)
        XCTAssertEqual(drafts[0].detail, "招商银行 600036 最新股价")
        XCTAssertTrue(drafts[0].isParsedComplete)
    }

    func testJsonFenceWithToolsTreatedAsMeofindTools() {
        let content = """
        ```json
        [
          {"tool":"web_fetch","args":{"url":"https://quote.eastmoney.com/sz000158.html"}},
          {"tool":"web_search","args":{"query":"常山北明"}}
        ]
        ```
        """
        let segments = AIStreamingContentPresenter.segments(from: content)
        XCTAssertEqual(segments.count, 1)
        guard case .meofindTools(let body, true) = segments[0] else {
            return XCTFail("expected tools from json fence")
        }
        let drafts = AIStreamingContentPresenter.toolDrafts(from: body)
        XCTAssertEqual(drafts.count, 2)
        XCTAssertEqual(drafts[0].tool, .webFetch)
        XCTAssertTrue(drafts[0].detail.contains("quote.eastmoney.com"))
        XCTAssertEqual(drafts[1].detail, "常山北明")
    }
}
