import XCTest
@testable import Explorer

final class ToolbarResponsiveLayoutTests: XCTestCase {
    func testWideWindowShowsAllMainIconsAndSearch() {
        let layout = ToolbarLayoutConfig.default
        let result = ToolbarResponsiveLayout.compute(
            windowWidth: 1600,
            layout: layout,
            searchAccessoryWidth: 52
        )

        let expectedMain = ToolbarResponsiveLayout.flatMainEntries(from: layout)
        XCTAssertEqual(result.visibleMain.map(\.id), expectedMain.map(\.id))
        XCTAssertTrue(result.overflowMain.isEmpty)
        XCTAssertEqual(result.searchFieldWidth, ToolbarResponsiveLayout.maxSearchFieldWidth)
    }

    func testNarrowWindowOverflowsFromRight() {
        let layout = ToolbarLayoutConfig.default
        let flat = ToolbarResponsiveLayout.flatMainEntries(from: layout)
        XCTAssertGreaterThan(flat.count, 4)

        let result = ToolbarResponsiveLayout.compute(
            windowWidth: 720,
            layout: layout,
            searchAccessoryWidth: 52
        )

        XCTAssertFalse(result.overflowMain.isEmpty)
        XCTAssertEqual(
            result.visibleMain.map(\.id) + result.overflowMain.map(\.id),
            flat.map(\.id)
        )
        // 溢出项应是主区从右向左收起的后缀
        XCTAssertEqual(result.overflowMain.map(\.id), Array(flat.suffix(result.overflowMain.count).map(\.id)))
    }

    func testVeryNarrowWindowHidesSearchBeforeEmptyingOverflowButton() {
        let layout = ToolbarLayoutConfig.default
        let result = ToolbarResponsiveLayout.compute(
            windowWidth: 420,
            layout: layout,
            searchAccessoryWidth: 52
        )

        XCTAssertTrue(result.showsOverflowButton)
        XCTAssertLessThan(result.visibleMain.count, ToolbarResponsiveLayout.flatMainEntries(from: layout).count)
    }

    func testContentWidthMonotonicWithEntryCount() {
        let layout = ToolbarLayoutConfig.default
        let flat = ToolbarResponsiveLayout.flatMainEntries(from: layout)
        var previous: CGFloat = -1
        for count in 0...flat.count {
            let width = ToolbarResponsiveLayout.contentWidth(for: Array(flat.prefix(count)))
            XCTAssertGreaterThanOrEqual(width, previous)
            previous = width
        }
    }
}
