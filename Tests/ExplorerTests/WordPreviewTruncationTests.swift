import AppKit
import XCTest
@testable import Explorer

final class WordPreviewTruncationTests: XCTestCase {
    func testTruncateForPreviewLeavesShortTextUnchanged() {
        let short = String(repeating: "字", count: 100)
        XCTAssertEqual(TextFilePreviewReader.truncateForPreview(short), short)
    }

    func testTruncateForPreviewCapsAtMaxCharactersAndAppendsMarker() {
        let long = String(repeating: "a", count: TextFilePreviewReader.maxCharacters + 5_000)
        let truncated = TextFilePreviewReader.truncateForPreview(long)
        XCTAssertTrue(truncated.hasSuffix(TextFilePreviewReader.truncationMarker))
        let body = String(truncated.dropLast(TextFilePreviewReader.truncationMarker.count))
        XCTAssertEqual(body.count, TextFilePreviewReader.maxCharacters)
        XCTAssertLessThan(truncated.count, long.count)
    }

    func testWordDocumentPayloadTruncatesTextContent() {
        let limit = TextFilePreviewReader.maxCharacters
        let plain = String(repeating: "W", count: limit + 10_000)
        let richText = NSAttributedString(string: plain)
        let payload = PreviewLoadPayload.wordDocument(text: plain, richText: richText)
        let text = try! XCTUnwrap(payload.textContent)
        XCTAssertTrue(text.hasSuffix(TextFilePreviewReader.truncationMarker))
        let body = String(text.dropLast(TextFilePreviewReader.truncationMarker.count))
        XCTAssertEqual(body.count, limit)
        XCTAssertEqual(payload.officeRichText?.length, plain.utf16.count)
    }

    func testWordDocumentTextPayloadHasNoRichText() {
        let limit = TextFilePreviewReader.maxCharacters
        let plain = String(repeating: "T", count: limit + 2_000)
        let payload = PreviewLoadPayload.wordDocumentText(plain)
        XCTAssertNil(payload.officeRichText)
        XCTAssertNil(payload.officeURL)
        let text = try! XCTUnwrap(payload.textContent)
        XCTAssertTrue(text.hasSuffix(TextFilePreviewReader.truncationMarker))
        let body = String(text.dropLast(TextFilePreviewReader.truncationMarker.count))
        XCTAssertEqual(body.count, limit)
    }
}

@MainActor
final class WordDocumentLazyFormattedTests: XCTestCase {
    private func makeDOCXSession(text: String) -> PreviewSession {
        let session = PreviewSession(
            hostWindowID: UUID(),
            file: FileItem(
                id: "/tmp/sample.docx",
                url: URL(fileURLWithPath: "/tmp/sample.docx"),
                name: "sample.docx",
                isDirectory: false,
                modificationDate: .distantPast,
                creationDate: .distantPast,
                size: 1024,
                isHidden: false,
                fileType: "docx",
                sizeDisplay: "1 KB",
                dateDisplay: "",
                creationDateDisplay: "",
                finderComment: "",
                tags: []
            )
        )
        session.content.textContent = text
        session.content.loadPhase = .loaded
        session.office.wordDocumentMode = .text
        return session
    }

    func testTextModeToolbarToggleDoesNotRequireRichText() {
        let session = makeDOCXSession(text: "Hello")
        XCTAssertNil(session.content.officeRichText)
        let ids = Set(session.previewToolbarItems(for: session.file).map(\.id))
        XCTAssertTrue(ids.contains("word-document-toggle-mode"))
        XCTAssertTrue(ids.contains("word-document-wrap"))
    }

    func testReleaseRichTextKeepsTruncatedPlainText() {
        let session = makeDOCXSession(text: "kept-plain")
        session.content.officeRichText = NSAttributedString(string: "huge-rich")
        session.office.wordDocumentMode = .formatted
        session.releaseWordDocumentRichTextKeepingText()
        XCTAssertNil(session.content.officeRichText)
        XCTAssertEqual(session.content.textContent, "kept-plain")
        XCTAssertEqual(session.content.loadPhase, .loaded)
    }

    func testFormattedModeUsesQuickLookURLWithoutLoadingPhase() {
        let session = makeDOCXSession(text: "plain")
        session.office.isWordDocumentModeSwitching = true
        session.office.wordDocumentMode = .formatted
        session.loadWordDocumentFormattedContentIfNeeded()
        XCTAssertEqual(session.content.officeURL, session.file.url)
        XCTAssertNil(session.content.officeRichText)
        XCTAssertEqual(session.content.loadPhase, .loaded)
        XCTAssertFalse(session.isLoading)
        // 转圈保持到 QL settled / timeout；加载函数本身不提前清掉。
        XCTAssertTrue(session.office.isWordDocumentModeSwitching)
        session.finishWordDocumentModeSwitch()
        XCTAssertFalse(session.office.isWordDocumentModeSwitching)
    }

    func testToggleBackToTextClearsSwitchingAndKeepsOfficeURLCache() {
        let session = makeDOCXSession(text: "plain")
        session.office.isWordDocumentModeSwitching = true
        session.office.wordDocumentMode = .formatted
        session.loadWordDocumentFormattedContentIfNeeded()
        let cached = session.content.officeURL
        XCTAssertNotNil(cached)

        session.office.wordDocumentMode = .text
        session.releaseWordDocumentRichTextKeepingText()
        XCTAssertEqual(session.content.officeURL, cached)
        XCTAssertEqual(session.content.textContent, "plain")
        XCTAssertFalse(session.office.isWordDocumentModeSwitching)

        let tokenBefore = session.office.reloadToken
        session.office.isWordDocumentModeSwitching = true
        session.office.wordDocumentMode = .formatted
        session.loadWordDocumentFormattedContentIfNeeded()
        XCTAssertEqual(session.content.officeURL, cached)
        XCTAssertEqual(session.office.reloadToken, tokenBefore)
        XCTAssertTrue(session.office.isWordDocumentModeSwitching)
    }

    func testToolbarShowsToggleWhileNotSwitching() {
        let session = makeDOCXSession(text: "Hello")
        let ids = Set(session.previewToolbarItems(for: session.file).map(\.id))
        XCTAssertTrue(ids.contains("word-document-toggle-mode"))
        session.office.isWordDocumentModeSwitching = true
        let switching = session.previewToolbarItems(for: session.file)
            .first(where: { $0.id == "word-document-toggle-mode" })
        XCTAssertEqual(switching?.isDisabled, true)
        XCTAssertEqual(switching?.menuSystemImage, "progress.indicator")
    }
}

final class PreviewTextWrapLayoutStrategyTests: XCTestCase {
    func testSmallDocumentsUseEntireContainerEnsure() {
        XCTAssertEqual(
            PreviewTextWrapLayout.ensureLayoutStrategy(documentLength: 100),
            .entireContainer
        )
        XCTAssertEqual(
            PreviewTextWrapLayout.ensureLayoutStrategy(
                documentLength: PreviewTextWrapLayout.eagerEnsureLayoutCharacterLimit
            ),
            .entireContainer
        )
    }

    func testLargeDocumentsUseCharacterPrefixOnly() {
        let over = PreviewTextWrapLayout.eagerEnsureLayoutCharacterLimit + 1
        XCTAssertEqual(
            PreviewTextWrapLayout.ensureLayoutStrategy(documentLength: over),
            .characterPrefix(length: PreviewTextWrapLayout.eagerEnsureLayoutCharacterLimit)
        )
        XCTAssertEqual(
            PreviewTextWrapLayout.ensureLayoutStrategy(documentLength: 600_000),
            .characterPrefix(length: PreviewTextWrapLayout.eagerEnsureLayoutCharacterLimit)
        )
    }

    func testEmptyDocumentUsesZeroPrefix() {
        XCTAssertEqual(
            PreviewTextWrapLayout.ensureLayoutStrategy(documentLength: 0),
            .characterPrefix(length: 0)
        )
    }
}
