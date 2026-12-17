import Foundation
import PDFKit
import UniformTypeIdentifiers

enum AIAttachmentResolver {
    static func pendingAttachment(at path: String) -> AIPendingAttachment {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            return AIPendingAttachment(path: path, displayName: name, kind: .directory)
        }
        let ext = url.pathExtension.lowercased()
        // 使用内置扩展名集合，避免依赖 @MainActor 的 PreviewTypeClassifier。
        if BuiltinPreviewExtensions.image.contains(ext)
            || BuiltinPreviewExtensions.quickLookImage.contains(ext) {
            return AIPendingAttachment(path: path, displayName: name, kind: .image)
        }
        if BuiltinPreviewExtensions.pdf.contains(ext) {
            return AIPendingAttachment(path: path, displayName: name, kind: .pdf)
        }
        if Self.spreadsheetExtensions.contains(ext) {
            return AIPendingAttachment(path: path, displayName: name, kind: .spreadsheet)
        }
        if isLikelyText(ext: ext, path: path) {
            return AIPendingAttachment(path: path, displayName: name, kind: .text)
        }
        return AIPendingAttachment(path: path, displayName: name, kind: .binary)
    }

    private static let spreadsheetExtensions: Set<String> = ["xlsx", "xls"]

    static func resolve(
        attachments: [AIPendingAttachment],
        supportsVision: Bool
    ) -> [AIResolvedAttachmentPart] {
        attachments.flatMap { resolveOne($0, supportsVision: supportsVision) }
    }

    private static func resolveOne(
        _ attachment: AIPendingAttachment,
        supportsVision: Bool
    ) -> [AIResolvedAttachmentPart] {
        switch attachment.kind {
        case .directory:
            return [.textBlock(directoryTreeBlock(path: attachment.path, name: attachment.displayName))]
        case .image:
            return resolveImage(attachment, supportsVision: supportsVision)
        case .pdf:
            return [.textBlock(pdfTextBlock(path: attachment.path, name: attachment.displayName))]
        case .spreadsheet:
            return [.textBlock(spreadsheetTextBlock(path: attachment.path, name: attachment.displayName))]
        case .text:
            return [.textBlock(textFileBlock(path: attachment.path, name: attachment.displayName))]
        case .binary:
            return [.textBlock(metadataBlock(path: attachment.path, name: attachment.displayName, note: L10n.AI.Attachment.binaryOnly))]
        }
    }

    private static func resolveImage(
        _ attachment: AIPendingAttachment,
        supportsVision: Bool
    ) -> [AIResolvedAttachmentPart] {
        let meta = metadataBlock(path: attachment.path, name: attachment.displayName, note: nil)
        guard supportsVision else {
            return [.textBlock(meta + "\n" + L10n.AI.Attachment.visionUnavailable)]
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: attachment.path),
              let size = attrs[.size] as? NSNumber,
              size.intValue <= AIAttachmentLimits.maxImageBytes,
              let data = try? Data(contentsOf: URL(fileURLWithPath: attachment.path))
        else {
            return [.textBlock(meta + "\n" + L10n.AI.Attachment.imageTooLarge)]
        }
        let mime = mimeType(forPath: attachment.path) ?? "image/jpeg"
        let payload = AIChatImagePayload(
            mimeType: mime,
            base64: data.base64EncodedString(),
            fileName: attachment.displayName
        )
        return [
            .textBlock(meta),
            .image(payload),
        ]
    }

    private static func textFileBlock(path: String, name: String) -> String {
        let header = metadataBlock(path: path, name: name, note: nil)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber
        else {
            return header + "\n" + L10n.AI.Attachment.readFailed
        }
        if size.intValue > AIAttachmentLimits.maxFileBytesForText {
            return header + "\n" + L10n.AI.Attachment.fileTooLarge
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
        else {
            return header + "\n" + L10n.AI.Attachment.readFailed
        }
        let clipped = clip(text, limit: AIAttachmentLimits.maxTextCharacters)
        return header + "\n```\n" + clipped + "\n```"
    }

    private static func spreadsheetTextBlock(path: String, name: String) -> String {
        let header = metadataBlock(path: path, name: name, note: L10n.AI.Attachment.spreadsheetExtracted)
        do {
            let text = try SpreadsheetPreviewLoader.loadText(from: URL(fileURLWithPath: path))
            let clipped = clip(text, limit: AIAttachmentLimits.maxSpreadsheetCharacters)
            return header + "\n```\n" + clipped + "\n```"
        } catch {
            return header + "\n" + L10n.AI.Attachment.spreadsheetFailed
        }
    }

    private static func pdfTextBlock(path: String, name: String) -> String {
        let header = metadataBlock(path: path, name: name, note: nil)
        guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else {
            return header + "\n" + L10n.AI.Attachment.readFailed
        }
        var parts: [String] = []
        var total = 0
        let pageCount = min(document.pageCount, AIAttachmentLimits.maxPDFPages)
        for index in 0..<pageCount {
            guard let page = document.page(at: index),
                  let pageText = page.string,
                  !pageText.isEmpty
            else { continue }
            parts.append(pageText)
            total += pageText.count
            if total >= AIAttachmentLimits.maxPDFCharacters { break }
        }
        let joined = parts.joined(separator: "\n\n")
        if joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return header + "\n" + L10n.AI.Attachment.pdfNoText
        }
        let clipped = clip(joined, limit: AIAttachmentLimits.maxPDFCharacters)
        return header + "\n" + clipped
    }

    private static func directoryTreeBlock(path: String, name: String) -> String {
        let header = "📁 \(name)\npath: \(path)"
        var lines: [String] = []
        var count = 0
        walkDirectory(
            path: path,
            prefix: "",
            depth: 0,
            lines: &lines,
            count: &count
        )
        if lines.isEmpty {
            return header + "\n" + L10n.AI.Attachment.emptyDirectory
        }
        let truncated = count >= AIAttachmentLimits.maxDirectoryEntries
        return header + "\n" + lines.joined(separator: "\n")
            + (truncated ? "\n" + L10n.AI.Attachment.directoryTruncated : "")
    }

    private static func walkDirectory(
        path: String,
        prefix: String,
        depth: Int,
        lines: inout [String],
        count: inout Int
    ) {
        guard depth <= AIAttachmentLimits.maxDirectoryDepth,
              count < AIAttachmentLimits.maxDirectoryEntries
        else { return }
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(atPath: path).sorted() else { return }
        for child in children {
            if child.hasPrefix(".") { continue }
            guard count < AIAttachmentLimits.maxDirectoryEntries else { return }
            let childPath = (path as NSString).appendingPathComponent(child)
            var isDirectory: ObjCBool = false
            fm.fileExists(atPath: childPath, isDirectory: &isDirectory)
            let marker = isDirectory.boolValue ? "📁" : "📄"
            lines.append("\(prefix)\(marker) \(child)")
            count += 1
            if isDirectory.boolValue {
                walkDirectory(
                    path: childPath,
                    prefix: prefix + "  ",
                    depth: depth + 1,
                    lines: &lines,
                    count: &count
                )
            }
        }
    }

    private static func metadataBlock(path: String, name: String, note: String?) -> String {
        var lines = ["📎 \(name)", "path: \(path)"]
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let size = attrs[.size] as? NSNumber {
            lines.append("size: \(ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file))")
        }
        let ext = URL(fileURLWithPath: path).pathExtension
        if !ext.isEmpty {
            lines.append("type: \(ext)")
        }
        if let note, !note.isEmpty {
            lines.append(note)
        }
        return lines.joined(separator: "\n")
    }

    private static func isLikelyText(ext: String, path: String) -> Bool {
        let lower = ext.lowercased()
        if BuiltinPreviewExtensions.text.contains(lower)
            || BuiltinPreviewExtensions.markdown.contains(lower)
            || BuiltinPreviewExtensions.html.contains(lower) {
            return true
        }
        let extra: Set<String> = [
            "json", "yml", "yaml", "toml", "xml", "csv", "tsv", "log", "txt",
            "swift", "kt", "java", "js", "ts", "tsx", "jsx", "py", "rb", "go",
            "rs", "c", "h", "cpp", "hpp", "m", "mm", "cs", "php", "sql", "sh",
            "zsh", "bash", "md", "markdown", "css", "scss", "less", "ini", "conf",
        ]
        if extra.contains(lower) { return true }
        // 无扩展名：尝试读一小段判断是否 UTF-8 文本
        if ext.isEmpty,
           let handle = FileHandle(forReadingAtPath: path) {
            defer { try? handle.close() }
            let data = handle.readData(ofLength: 512)
            return String(data: data, encoding: .utf8) != nil
        }
        return false
    }

    private static func mimeType(forPath path: String) -> String? {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType {
            return mime
        }
        switch ext {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        default: return nil
        }
    }

    private static func clip(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let end = text.index(text.startIndex, offsetBy: limit)
        return String(text[..<end]) + "\n\n" + L10n.AI.Attachment.truncated
    }
}
