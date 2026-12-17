import AppKit
import XCTest
@testable import Explorer

final class ToolbarContextMenuHitTestingTests: XCTestCase {
    func testEditableTextFieldIsRecognized() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.isEditable = true
        XCTAssertTrue(ToolbarContextMenuHitTesting.isInsideEditableText(field))
    }

    func testNonEditableLabelIsNotEditableText() {
        let label = NSTextField(labelWithString: "Browse Settings")
        XCTAssertFalse(ToolbarContextMenuHitTesting.isInsideEditableText(label))
    }

    func testDescendantOfEditableFieldIsRecognized() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.isEditable = true
        let child = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        field.addSubview(child)
        XCTAssertTrue(ToolbarContextMenuHitTesting.isInsideEditableText(child))
    }

    func testContentTopEdgeIsNotTitlebarToolbarRegion() {
        // 模拟内容区顶边下方一点（右侧标签栏所在），不得判为工具栏。
        let content = NSRect(x: 0, y: 0, width: 1000, height: 700)
        let justBelowContentTop = NSPoint(x: 900, y: content.maxY - 1)
        XCTAssertFalse(
            ToolbarContextMenuHitTesting.isLocationInTitlebarToolbarRegion(
                locationInWindow: justBelowContentTop,
                contentLayoutRect: content
            )
        )
    }

    func testAboveContentTopIsTitlebarToolbarRegion() {
        let content = NSRect(x: 0, y: 0, width: 1000, height: 700)
        let inTitlebar = NSPoint(x: 200, y: content.maxY + 8)
        XCTAssertTrue(
            ToolbarContextMenuHitTesting.isLocationInTitlebarToolbarRegion(
                locationInWindow: inTitlebar,
                contentLayoutRect: content
            )
        )
    }

    func testTrafficLightsAreaIsNotTitlebarToolbarRegion() {
        let content = NSRect(x: 0, y: 0, width: 1000, height: 700)
        let nearTrafficLights = NSPoint(x: 40, y: content.maxY + 8)
        XCTAssertFalse(
            ToolbarContextMenuHitTesting.isLocationInTitlebarToolbarRegion(
                locationInWindow: nearTrafficLights,
                contentLayoutRect: content
            )
        )
    }
}
