import XCTest
@testable import FileList

final class FileListDirectoryMetadataRefreshTests: XCTestCase {
    func testMergePreservingMetadataKeepsSiblingSizesWhenListingChanges() {
        let kept = makeDirectoryRow(id: "/tmp/keep", sizeDisplay: "1.5 MB", size: 1_500_000)
        let removed = makeDirectoryRow(id: "/tmp/gone", sizeDisplay: "200 KB", size: 200_000)
        let incoming = [
            makeDirectoryRow(id: "/tmp/keep", sizeDisplay: "--", size: -1),
            makeDirectoryRow(id: "/tmp/new", sizeDisplay: "--", size: -1)
        ]

        let merged = FileListDirectoryMetadataRefresh.mergePreservingMetadata(
            incoming: incoming,
            existing: [kept, removed],
            providers: .init(directorySize: nil, directoryItemCount: nil)
        )

        XCTAssertEqual(merged[0].id, "/tmp/keep")
        XCTAssertEqual(merged[0].sizeDisplay, "1.5 MB")
        XCTAssertEqual(merged[0].size, 1_500_000)
        XCTAssertEqual(merged[1].id, "/tmp/new")
        XCTAssertEqual(merged[1].sizeDisplay, "--")
    }

    func testMergePreservingMetadataPrefersProviderOverStaleRowCache() {
        let existing = makeDirectoryRow(id: "/tmp/dir", sizeDisplay: "1 KB", size: 1024)
        let incoming = [makeDirectoryRow(id: "/tmp/dir", sizeDisplay: "--", size: -1)]

        let merged = FileListDirectoryMetadataRefresh.mergePreservingMetadata(
            incoming: incoming,
            existing: [existing],
            providers: .init(
                directorySize: { _ in
                    DirectorySizeDisplayInfo(sortableSize: 4096, text: "4 KB")
                },
                directoryItemCount: nil
            )
        )

        XCTAssertEqual(merged[0].sizeDisplay, "4 KB")
        XCTAssertEqual(merged[0].size, 4096)
    }

    private func makeDirectoryRow(id: String, sizeDisplay: String, size: Int64) -> FileListRow {
        FileListRow(
            id: id,
            name: URL(fileURLWithPath: id).lastPathComponent,
            fileType: "Folder",
            sizeDisplay: sizeDisplay,
            childCountDisplay: nil,
            dateDisplay: "",
            creationDateDisplay: "",
            addedDateDisplay: "",
            comment: "",
            tagsDisplay: "",
            size: size,
            modificationDate: .distantPast,
            isDirectory: true,
            isHidden: false,
            isParentDirectoryEntry: false,
            iconPath: id,
            depth: 0,
            parentID: nil,
            isExpandable: true,
            isExpanded: false,
            isExpanding: false,
            expandErrorMessage: nil
        )
    }
}
