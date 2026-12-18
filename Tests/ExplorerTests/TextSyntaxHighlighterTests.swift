import AppKit
import XCTest
@testable import Explorer

final class TextSyntaxHighlighterTests: XCTestCase {
    func testSupportsCommonCodeExtensions() {
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "py"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "php"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "swift"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "js"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "java"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "go"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "rb"))
        XCTAssertTrue(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "sql"))
        XCTAssertFalse(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "txt"))
        XCTAssertFalse(TextSyntaxHighlighter.supportsHighlighting(fileExtension: "log"))
    }

    func testPythonHighlightAppliesKeywordColor() {
        let source = "def hello():\n    return True\n"
        let highlighted = TextSyntaxHighlighter.highlightedText(
            text: source,
            fileExtension: "py",
            fontSize: 12,
            isDark: false
        )
        XCTAssertTrue(hasNonDefaultForeground(in: highlighted), "Python keywords should be colored")
    }

    func testPHPHighlightAppliesKeywordAndVariableColor() {
        let source = "<?php\n$foo = 'bar';\necho $foo;\n"
        let highlighted = TextSyntaxHighlighter.highlightedText(
            text: source,
            fileExtension: "php",
            fontSize: 12,
            isDark: false
        )
        XCTAssertTrue(hasNonDefaultForeground(in: highlighted), "PHP keywords/variables should be colored")
    }

    func testApplyHighlightColorsInPlacePreservesLength() {
        let source = "func demo() -> Int { return 1 }"
        let highlighted = TextSyntaxHighlighter.highlightedText(
            text: source,
            fileExtension: "swift",
            fontSize: 12,
            isDark: true
        )
        let storage = NSTextStorage(string: source)
        TextSyntaxHighlighter.applyHighlightColorsInPlace(to: storage, from: highlighted)
        XCTAssertEqual(storage.length, highlighted.length)
        XCTAssertTrue(hasNonDefaultForeground(in: storage), "In-place coloring should keep syntax colors")
    }

    private func hasNonDefaultForeground(in attributed: NSAttributedString) -> Bool {
        guard attributed.length > 0 else { return false }
        var found = false
        var firstColor: NSColor?
        attributed.enumerateAttribute(
            .foregroundColor,
            in: NSRange(location: 0, length: attributed.length)
        ) { value, _, stop in
            guard let color = value as? NSColor else { return }
            if firstColor == nil {
                firstColor = color
                return
            }
            if !color.isEqual(firstColor) {
                found = true
                stop.pointee = true
            }
        }
        return found
    }
}
