import Foundation

enum AIAttachmentKind: String, Codable, Sendable {
    case text
    case image
    case pdf
    case spreadsheet
    case directory
    case binary
}

/// 发送前挂在输入区的引用（chip）。
struct AIPendingAttachment: Identifiable, Equatable, Sendable {
    var id: UUID
    var path: String
    var displayName: String
    var kind: AIAttachmentKind

    init(id: UUID = UUID(), path: String, displayName: String, kind: AIAttachmentKind) {
        self.id = id
        self.path = path
        self.displayName = displayName
        self.kind = kind
    }
}

struct AIChatImagePayload: Equatable, Sendable {
    var mimeType: String
    var base64: String
    var fileName: String
}

enum AIResolvedAttachmentPart: Equatable, Sendable {
    /// 注入到用户文本上下文中的说明块。
    case textBlock(String)
    /// 供视觉模型使用的图片（OpenAI 兼容多模态）。
    case image(AIChatImagePayload)
}

enum AIAttachmentLimits {
    static let maxTextCharacters = 80_000
    static let maxFileBytesForText = 2 * 1024 * 1024
    static let maxImageBytes = 4 * 1024 * 1024
    static let maxDirectoryEntries = 200
    static let maxDirectoryDepth = 3
    static let maxPDFPages = 40
    static let maxPDFCharacters = 60_000
    static let maxSpreadsheetCharacters = 80_000
}
