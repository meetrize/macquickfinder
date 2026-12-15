import XCTest
@testable import FileList

final class FileListTableSelectionTests: XCTestCase {
    func testShiftRangeSelectsInclusiveRows() {
        let indexes = FileListInteractionCoordinator.rowIndexesInShiftRange(
            anchorRow: 2,
            targetRow: 5,
            rowCount: 10
        )
        XCTAssertEqual(indexes, IndexSet(integersIn: 2...5))
    }

    func testShiftRangeWorksInReverse() {
        let indexes = FileListInteractionCoordinator.rowIndexesInShiftRange(
            anchorRow: 5,
            targetRow: 2,
            rowCount: 10
        )
        XCTAssertEqual(indexes, IndexSet(integersIn: 2...5))
    }

    func testShiftRangeClampsToRowCount() {
        let indexes = FileListInteractionCoordinator.rowIndexesInShiftRange(
            anchorRow: -3,
            targetRow: 99,
            rowCount: 4
        )
        XCTAssertEqual(indexes, IndexSet(integersIn: 0...3))
    }

    func testShiftRangeEmptyWhenNoRows() {
        let indexes = FileListInteractionCoordinator.rowIndexesInShiftRange(
            anchorRow: 0,
            targetRow: 2,
            rowCount: 0
        )
        XCTAssertTrue(indexes.isEmpty)
    }

    func testCommandToggleAddsRow() {
        let indexes = FileListInteractionCoordinator.rowIndexesAfterCommandToggle(
            current: IndexSet([1]),
            row: 3,
            rowCount: 5
        )
        XCTAssertEqual(indexes, IndexSet([1, 3]))
    }

    func testCommandToggleRemovesRow() {
        let indexes = FileListInteractionCoordinator.rowIndexesAfterCommandToggle(
            current: IndexSet([1, 3]),
            row: 1,
            rowCount: 5
        )
        XCTAssertEqual(indexes, IndexSet([3]))
    }

    func testCommandToggleIgnoresOutOfBounds() {
        let current = IndexSet([1])
        let indexes = FileListInteractionCoordinator.rowIndexesAfterCommandToggle(
            current: current,
            row: 9,
            rowCount: 5
        )
        XCTAssertEqual(indexes, current)
    }

    func testPlainClickOnMultiSelectionCollapsesOnMouseUp() {
        XCTAssertTrue(
            FileListInteractionCoordinator.shouldCollapseMultiSelectionOnMouseUp(
                selectedCount: 3,
                clickedIsSelected: true,
                didDragDuringPointerSession: false,
                modifierFlags: []
            )
        )
    }

    func testPlainClickCollapseSkippedWhenDragged() {
        XCTAssertFalse(
            FileListInteractionCoordinator.shouldCollapseMultiSelectionOnMouseUp(
                selectedCount: 3,
                clickedIsSelected: true,
                didDragDuringPointerSession: true,
                modifierFlags: []
            )
        )
    }

    func testPlainClickCollapseSkippedForSoleSelection() {
        XCTAssertFalse(
            FileListInteractionCoordinator.shouldCollapseMultiSelectionOnMouseUp(
                selectedCount: 1,
                clickedIsSelected: true,
                didDragDuringPointerSession: false,
                modifierFlags: []
            )
        )
    }

    func testPlainClickCollapseSkippedWithCommandModifier() {
        XCTAssertFalse(
            FileListInteractionCoordinator.shouldCollapseMultiSelectionOnMouseUp(
                selectedCount: 3,
                clickedIsSelected: true,
                didDragDuringPointerSession: false,
                modifierFlags: .command
            )
        )
    }
}
