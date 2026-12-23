import Foundation

enum TextFilePreviewReader {
    static let maxCharacters = 60_000
    static let truncationMarker = "\n\n[Content truncated...]"

    /// 将预览纯文本截断到 `maxCharacters`，并附加 truncation marker（Word / 普通文本共用）。
    static func truncateForPreview(_ content: String) -> String {
        guard content.count > maxCharacters else { return content }
        return String(content.prefix(maxCharacters)) + truncationMarker
    }

    static func readPreview(from url: URL) throws -> String {
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let maxBytes = min(max(fileSize, 0), maxCharacters * 4 + 16)
        var data = handle.readData(ofLength: maxBytes)
        while !data.isEmpty, String(data: data, encoding: .utf8) == nil {
            data.removeLast()
        }

        guard var content = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }

        if content.count > maxCharacters {
            content = truncateForPreview(content)
        } else if fileSize > data.count {
            content += truncationMarker
        }

        return content
    }
}
