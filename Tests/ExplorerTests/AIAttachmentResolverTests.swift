import Foundation
import Testing
@testable import Explorer

struct AIAttachmentResolverTests {
    @Test func classifiesTextAndDirectory() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIAttach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("note.txt")
        try "hello attachment".write(to: file, atomically: true, encoding: .utf8)

        let textPending = AIAttachmentResolver.pendingAttachment(at: file.path)
        #expect(textPending.kind == .text)

        let dirPending = AIAttachmentResolver.pendingAttachment(at: dir.path)
        #expect(dirPending.kind == .directory)

        let parts = AIAttachmentResolver.resolve(attachments: [textPending], supportsVision: false)
        #expect(parts.contains { part in
            if case .textBlock(let block) = part {
                return block.contains("hello attachment")
            }
            return false
        })
    }

    @Test func directoryTreeIncludesChildName() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIAttachDir-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "x".write(to: dir.appendingPathComponent("child.md"), atomically: true, encoding: .utf8)
        let pending = AIAttachmentResolver.pendingAttachment(at: dir.path)
        let parts = AIAttachmentResolver.resolve(attachments: [pending], supportsVision: false)
        guard case .textBlock(let block) = parts.first else {
            Issue.record("expected text block")
            return
        }
        #expect(block.contains("child.md"))
    }

    @Test func imageWithoutVisionStaysMetadata() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIAttachImg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Minimal PNG header bytes — not a valid image decode, but classified by extension.
        let file = dir.appendingPathComponent("shot.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: file)
        let pending = AIAttachmentResolver.pendingAttachment(at: file.path)
        #expect(pending.kind == .image)
        let parts = AIAttachmentResolver.resolve(attachments: [pending], supportsVision: false)
        #expect(parts.allSatisfy {
            if case .textBlock = $0 { return true }
            return false
        })
    }

    @Test func classifiesSpreadsheetByExtension() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIAttachXlsx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("book.xlsx")
        try Data("not-a-real-xlsx".utf8).write(to: file)
        let pending = AIAttachmentResolver.pendingAttachment(at: file.path)
        #expect(pending.kind == .spreadsheet)
        let parts = AIAttachmentResolver.resolve(attachments: [pending], supportsVision: false)
        guard case .textBlock(let block) = parts.first else {
            Issue.record("expected text block")
            return
        }
        // 无效 xlsx 会走失败文案，但仍是文本块而非纯 binary 元数据。
        #expect(block.contains("book.xlsx"))
        #expect(!block.contains(L10n.AI.Attachment.binaryOnly) || block.contains(L10n.AI.Attachment.spreadsheetFailed))
    }
}
