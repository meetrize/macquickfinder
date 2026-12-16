import Foundation
import XCTest
@testable import Explorer

@MainActor
final class PreviewLoadPayloadTests: XCTestCase {
    private func makeSession() -> PreviewSession {
        PreviewSession(
            hostWindowID: UUID(),
            file: FileItem(
                id: "file-a",
                url: URL(fileURLWithPath: "/tmp/file-a.txt"),
                name: "file-a.txt",
                isDirectory: false,
                modificationDate: .distantPast,
                creationDate: .distantPast,
                size: 0,
                isHidden: false,
                fileType: "txt",
                sizeDisplay: "0 B",
                dateDisplay: "",
                creationDateDisplay: "",
                finderComment: "",
                tags: []
            )
        )
    }

    func testApplyUnavailableClearsBinaryContentAndMarksLoaded() async {
        let session = makeSession()
        session.content.textContent = "stale"
        session.content.archiveEntries = [
            ArchiveEntryPreview(path: "a.txt", isDirectory: false, size: 1)
        ]

        let applied = await session.applyLoadPayload(.unavailable, expectedItemID: "file-a")
        XCTAssertTrue(applied)

        XCTAssertNil(session.content.image)
        XCTAssertNil(session.content.pdfDocument)
        XCTAssertNil(session.content.mediaPlayer)
        XCTAssertTrue(session.content.archiveEntries.isEmpty)
        XCTAssertEqual(session.content.textContent, "stale")
        if case .loaded = session.content.loadPhase {
            // expected
        } else {
            XCTFail("Expected loaded phase")
        }
    }

    func testApplyFailureSetsErrorPhase() async {
        let session = makeSession()
        let applied = await session.applyLoadPayload(.failure("boom"), expectedItemID: "file-a")
        XCTAssertTrue(applied)
        if case .failed("boom") = session.content.loadPhase {
            // expected
        } else {
            XCTFail("Expected failed phase")
        }
    }

    func testApplyRejectsStaleItemID() async {
        let session = makeSession()
        let applied = await session.applyLoadPayload(.text("hello"), expectedItemID: "other-id")
        XCTAssertFalse(applied)
        XCTAssertTrue(session.content.textContent.isEmpty)
    }
}
