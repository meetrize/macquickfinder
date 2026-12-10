import XCTest
@testable import Explorer

@MainActor
final class ExplorerWindowSessionStoreTests: XCTestCase {
    func testCommitSelectionIncrementsEpochAndDedups() {
        let store = ExplorerWindowSessionStore()
        XCTAssertEqual(store.selectionEpoch, 0)

        store.commitSelection(["a"])
        XCTAssertEqual(store.selection, ["a"])
        XCTAssertEqual(store.selectionEpoch, 1)

        store.commitSelection(["a"])
        XCTAssertEqual(store.selectionEpoch, 1)

        store.commitSelection(["a", "b"])
        XCTAssertEqual(store.selectionEpoch, 2)
    }

    func testPrimaryPreviewIDFollowsListingOrder() {
        let store = ExplorerWindowSessionStore()
        let items = [
            makeItem(id: "/tmp/a", name: "a"),
            makeItem(id: "/tmp/b", name: "b"),
            makeItem(id: "/tmp/c", name: "c"),
        ]
        store.commitSelection(["/tmp/c", "/tmp/a"])
        XCTAssertEqual(store.primaryPreviewID(in: items), "/tmp/a")
    }

    func testSubtractAndClear() {
        let store = ExplorerWindowSessionStore(selection: ["a", "b", "c"])
        store.subtractFromSelection(["b"])
        XCTAssertEqual(store.selection, ["a", "c"])
        store.clearSelection()
        XCTAssertTrue(store.selection.isEmpty)
    }

    private func makeItem(id: String, name: String) -> FileItem {
        let url = URL(fileURLWithPath: id)
        return FileItem(
            id: id,
            url: url,
            name: name,
            isDirectory: false,
            modificationDate: .distantPast,
            creationDate: .distantPast,
            size: 1,
            isHidden: false,
            fileType: "txt",
            sizeDisplay: "1 B",
            dateDisplay: "",
            creationDateDisplay: "",
            finderComment: "",
            tags: []
        )
    }
}
