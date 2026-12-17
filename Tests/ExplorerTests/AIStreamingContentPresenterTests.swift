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
}
