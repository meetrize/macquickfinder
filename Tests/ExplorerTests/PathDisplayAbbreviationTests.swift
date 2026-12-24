import AppKit
import XCTest
@testable import Explorer

final class PathDisplayAbbreviationTests: XCTestCase {
    private let font = NSFont.systemFont(ofSize: 13, weight: .semibold)

    func testBasename() {
        XCTAssertEqual(PathDisplayAbbreviation.basename(for: "/"), "/")
        XCTAssertEqual(PathDisplayAbbreviation.basename(for: "/Users/me/Documents"), "Documents")
        XCTAssertEqual(PathDisplayAbbreviation.basename(for: "/Volumes/SSD4T"), "SSD4T")
    }

    func testFitReturnsFullPathWhenWideEnough() {
        let path = "/Users/me/Documents"
        let width = PathDisplayAbbreviation.textWidth(
            path,
            attributes: [.font: font]
        ) + 20
        XCTAssertEqual(
            PathDisplayAbbreviation.fit(path, maxWidth: width, font: font),
            path
        )
    }

    func testFitKeepsRootAndLeafWhenNarrow() {
        let path = "/Volumes/SSD4T/pro/macquickfinder/Sources/Explorer"
        let fullWidth = PathDisplayAbbreviation.textWidth(
            path,
            attributes: [.font: font]
        )
        let abbreviated = PathDisplayAbbreviation.fit(
            path,
            maxWidth: max(80, fullWidth * 0.45),
            font: font
        )
        XCTAssertTrue(abbreviated.contains("Volumes"), abbreviated)
        XCTAssertTrue(abbreviated.hasSuffix("Explorer"), abbreviated)
        XCTAssertTrue(abbreviated.contains("…"), abbreviated)
        XCTAssertLessThan(
            PathDisplayAbbreviation.textWidth(abbreviated, attributes: [.font: font]),
            fullWidth
        )
    }
}
