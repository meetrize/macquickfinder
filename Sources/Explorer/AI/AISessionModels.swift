import Foundation

enum AIChatRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

struct AIChatMessage: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var role: AIChatRole
    var content: String
    var createdAt: Date
    var modelID: String?
    var providerID: UUID?
    var tokenUsageJSON: String?
    /// 发送时附带的文件名（仅展示；正文已在 content 中）。
    var attachmentNames: [String]?

    init(
        id: UUID = UUID(),
        role: AIChatRole,
        content: String,
        createdAt: Date = Date(),
        modelID: String? = nil,
        providerID: UUID? = nil,
        tokenUsageJSON: String? = nil,
        attachmentNames: [String]? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.modelID = modelID
        self.providerID = providerID
        self.tokenUsageJSON = tokenUsageJSON
        self.attachmentNames = attachmentNames
    }
}

struct AIChatSession: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var sourceTag: String
    var pinned: Bool
    var messages: [AIChatMessage]

    init(
        id: UUID = UUID(),
        title: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sourceTag: String = "interactive",
        pinned: Bool = false,
        messages: [AIChatMessage] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sourceTag = sourceTag
        self.pinned = pinned
        self.messages = messages
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !Self.looksLikeRawContextTitle(trimmed) {
            return trimmed
        }
        if let firstUser = messages.first(where: { $0.role == .user }) {
            let auto = Self.makeAutoTitle(from: firstUser)
            return auto.isEmpty ? L10n.AI.Chat.newSession : auto
        }
        return trimmed.isEmpty ? L10n.AI.Chat.newSession : trimmed
    }

    private static func looksLikeRawContextTitle(_ text: String) -> Bool {
        text.contains("path:")
            || text.contains("📎")
            || text.hasPrefix("[MeoFind")
            || text.contains("\n---")
    }

    /// 从用户消息提炼短标题：去掉模式提示、附件元数据与代码围栏，避免顶栏出现路径/文件名块。
    static func makeAutoTitle(from message: AIChatMessage) -> String {
        var text = message.content
        if text.hasPrefix("["),
           let end = text.range(of: "]\n\n") ?? text.range(of: "]\n") {
            text = String(text[end.upperBound...])
        }
        if let sep = text.range(of: "\n\n---\n\n", options: .backwards) {
            text = String(text[sep.upperBound...])
        }
        text = text
            .components(separatedBy: .newlines)
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return false }
                if trimmed.hasPrefix("📎") { return false }
                if trimmed.hasPrefix("path:") { return false }
                if trimmed.hasPrefix("size:") { return false }
                if trimmed.hasPrefix("type:") { return false }
                if trimmed.hasPrefix("```") { return false }
                if trimmed.hasPrefix("📁") { return false }
                return true
            }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if text.isEmpty,
           let names = message.attachmentNames?.filter({ !$0.isEmpty }),
           !names.isEmpty {
            text = names.prefix(2).joined(separator: ", ")
        }

        guard !text.isEmpty else { return "" }
        if text.count <= 36 { return text }
        return String(text.prefix(36)) + "…"
    }
}
