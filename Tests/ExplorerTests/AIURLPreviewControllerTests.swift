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

    func testDismissClearsActiveOverlay() async {
        let controller = AIURLPreviewController.shared
        controller.dismiss()

        let loadTask = Task {
            _ = await controller.presentAndLoad(
                URL(string: "https://example.com/")!,
                timeout: 0.3
            )
        }
        // presentAndLoad 在续体挂起前会设置 activeURL。
        await Task.yield()
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertTrue(controller.isActive)
        XCTAssertNotNil(controller.activeURL)

        controller.dismiss()
        XCTAssertFalse(controller.isActive)
        XCTAssertNil(controller.activeURL)
        XCTAssertTrue(controller.addressBarText.isEmpty)

        _ = await loadTask.value
    }
}
