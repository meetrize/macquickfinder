import XCTest
@testable import Explorer

final class DirectoryContentSearchKeyboardTests: XCTestCase {
    func testArrowDownMovesSelectionForward() {
        let event = keyEvent(keyCode: 125)
        XCTAssertEqual(DirectoryContentSearchKeyboard.action(for: event), .moveSelection(forward: true))
    }

    func testCommandGFindsNext() {
        let event = keyEvent(keyCode: 5, modifiers: .command, characters: "g")
        XCTAssertEqual(DirectoryContentSearchKeyboard.action(for: event), .findNext)
    }

    func testEscapeDismisses() {
        let event = keyEvent(keyCode: 53)
        XCTAssertEqual(DirectoryContentSearchKeyboard.action(for: event), .dismiss)
    }

    func testSpaceMapsToShowPreview() {
        let event = keyEvent(keyCode: 49)
        XCTAssertEqual(DirectoryContentSearchKeyboard.action(for: event), .showPreview)
    }

    @MainActor
    func testDeferToTextInputWhenMarkedText() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 180, height: 40))
        window.contentView = textView
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        textView.setMarkedText(
            "ni",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )

        let space = keyEvent(keyCode: 49)
        XCTAssertTrue(
            DirectoryContentSearchKeyboardPriority.shouldDeferToTextInput(for: space, in: window)
        )

        textView.unmarkText()
        window.close()
    }

    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String = ""
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }
}
