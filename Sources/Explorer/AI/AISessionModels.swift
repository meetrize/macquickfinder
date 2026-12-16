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
        if !trimmed.isEmpty { return trimmed }
        if let firstUser = messages.first(where: { $0.role == .user }) {
            let text = firstUser.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count <= 36 { return text.isEmpty ? L10n.AI.Chat.newSession : text }
            return String(text.prefix(36)) + "…"
        }
        return L10n.AI.Chat.newSession
    }
}
