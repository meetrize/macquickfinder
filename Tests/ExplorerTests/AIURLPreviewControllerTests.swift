import XCTest
@testable import Explorer

@MainActor
final class AIURLPreviewControllerTests: XCTestCase {
    func testParseUserEnteredURLAddsHTTPScheme() {
        let url = AIURLPreviewController.parseUserEnteredURL("localhost:8765/app")
        XCTAssertEqual(url?.scheme, "http")
        XCTAssertEqual(url?.host, "localhost")
        XCTAssertEqual(url?.port, 8765)
        XCTAssertEqual(url?.path, "/app")
    }

    func testParseUserEnteredURLKeepsHTTPS() {
        let url = AIURLPreviewController.parseUserEnteredURL("https://example.com/x")
        XCTAssertEqual(url?.absoluteString, "https://example.com/x")
    }

    func testParseUserEnteredURLRejectsEmpty() {
        XCTAssertNil(AIURLPreviewController.parseUserEnteredURL("   "))
    }
}
