import Foundation

enum AIChatRole: String, Codable, Sendable {
    case system
    case user
    case assistant
    /// 本机执行「应用建议」的结果回执（UI 非「你」；wire 映射为 user 文本）。
    case localAction
}

/// 本机动作链整体结果（用于气泡强调与「让 AI 继续」）。
enum AILocalActionStatus: String, Codable, Sendable {
    case ok
    case failed
    case skipped
    case mixed
}

/// 用户消息里注入的工作区/模式元数据（仅 UI；完整 wire 文本仍在 `content`）。
struct AIMessageContextMeta: Codable, Equatable, Sendable {
    var cwd: String
    var selectedSummary: String
    var modeTitle: String
    /// 是否包含 meofind-actions 等协议说明（展开「发送上下文」时可见）。
    var includesProtocolHint: Bool

    init(
        cwd: String,
        selectedSummary: String,
        modeTitle: String,
        includesProtocolHint: Bool = true
    ) {
        self.cwd = cwd
        self.selectedSummary = selectedSummary
        self.modeTitle = modeTitle
        self.includesProtocolHint = includesProtocolHint
    }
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
    /// 用户可见主文案（不含工作区/模式/附件注入）。旧会话为 nil，靠剥离启发式兜底。
    var displayPrompt: String?
    /// 工作区 / 任务模式等元信息芯片数据。
    var contextMeta: AIMessageContextMeta?
    /// `localAction`：触发本机执行的助手消息 ID。
    var relatedAssistantMessageID: UUID?
    /// `localAction`：整链结果状态。
    var localActionStatus: AILocalActionStatus?
    /// 自动解读等系统跟进：仍进 wire，UI 列表跳过（旧会话缺省为 false）。
    var hiddenFromUI: Bool?

    init(
        id: UUID = UUID(),
        role: AIChatRole,
        content: String,
        createdAt: Date = Date(),
        modelID: String? = nil,
        providerID: UUID? = nil,
        tokenUsageJSON: String? = nil,
        attachmentNames: [String]? = nil,
        displayPrompt: String? = nil,
        contextMeta: AIMessageContextMeta? = nil,
        relatedAssistantMessageID: UUID? = nil,
        localActionStatus: AILocalActionStatus? = nil,
        hiddenFromUI: Bool? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.modelID = modelID
        self.providerID = providerID
        self.tokenUsageJSON = tokenUsageJSON
        self.attachmentNames = attachmentNames
        self.displayPrompt = displayPrompt
        self.contextMeta = contextMeta
        self.relatedAssistantMessageID = relatedAssistantMessageID
        self.localActionStatus = localActionStatus
        self.hiddenFromUI = hiddenFromUI
    }

    /// 构建发给模型的请求消息：`localAction` 映射为 user 文本（多数 API 不认自定义 role）。
    func asRequestMessage() -> AIChatRequestMessage {
        switch role {
        case .localAction:
            // 历史里的本机摘要可能含巨型 heredoc；发模型前压缩，避免后续轮次撑爆上下文。
            return AIChatRequestMessage(
                role: .user,
                content: AILocalActionWireCompactor.compact(content)
            )
        case .system, .user, .assistant:
            return AIChatRequestMessage(role: role, content: content)
        }
    }

    /// 气泡主文案：优先 `displayPrompt`，否则从完整 `content` 剥离注入块。
    var visiblePrompt: String {
        if let displayPrompt {
            let trimmed = displayPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return displayPrompt }
        }
        return Self.stripInjectedContext(from: content, attachmentNames: attachmentNames)
    }

    /// 气泡是否应展示「发送上下文」折叠区（有注入元数据或内容明显长于可见提示词）。
    var showsInjectedContextDisclosure: Bool {
        if contextMeta != nil { return true }
        let visible = visiblePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return full.count > visible.count + 8
    }

    /// 去掉模式提示、附件元数据与代码围栏，留下用户提示词。
    static func stripInjectedContext(from raw: String, attachmentNames: [String]? = nil) -> String {
        var text = raw

        // 丢掉最后一个 `[MeoFind …]` 标题行及其之前的全部注入（工作区说明 + 任务模式）。
        let lines = text.components(separatedBy: .newlines)
        if let lastHeader = lines.lastIndex(where: {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("[MeoFind")
        }) {
            text = lines
                .suffix(from: lastHeader + 1)
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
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
                if trimmed.hasPrefix("[MeoFind") { return false }
                return true
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if text.isEmpty,
           let names = attachmentNames?.filter({ !$0.isEmpty }),
           !names.isEmpty {
            return names.joined(separator: ", ")
        }
        return text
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
    /// 会话级引导式流程快照（切换历史时恢复侧栏）。
    var guidedWorkflowRun: AIGuidedWorkflowRun?
    /// 会话级 TAP 验收计划（无流程 Run 时恢复侧栏）。
    var acceptancePlan: AITaskAcceptancePlan?

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, sourceTag, pinned, messages
        case guidedWorkflowRun, acceptancePlan
    }

    init(
        id: UUID = UUID(),
        title: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sourceTag: String = "interactive",
        pinned: Bool = false,
        messages: [AIChatMessage] = [],
        guidedWorkflowRun: AIGuidedWorkflowRun? = nil,
        acceptancePlan: AITaskAcceptancePlan? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sourceTag = sourceTag
        self.pinned = pinned
        self.messages = messages
        self.guidedWorkflowRun = guidedWorkflowRun
        self.acceptancePlan = acceptancePlan
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        sourceTag = try c.decodeIfPresent(String.self, forKey: .sourceTag) ?? "interactive"
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        messages = try c.decodeIfPresent([AIChatMessage].self, forKey: .messages) ?? []
        guidedWorkflowRun = try c.decodeIfPresent(AIGuidedWorkflowRun.self, forKey: .guidedWorkflowRun)
        acceptancePlan = try c.decodeIfPresent(AITaskAcceptancePlan.self, forKey: .acceptancePlan)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(sourceTag, forKey: .sourceTag)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(messages, forKey: .messages)
        try c.encodeIfPresent(guidedWorkflowRun, forKey: .guidedWorkflowRun)
        try c.encodeIfPresent(acceptancePlan, forKey: .acceptancePlan)
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !Self.looksLikeRawContextTitle(trimmed) {
            return trimmed
        }
        // 忽略本机执行回执与隐藏跟进泡，避免标题变成「[MeoFind 动作结果]…」
        if let firstUser = messages.first(where: {
            $0.role == .user && $0.hiddenFromUI != true
        }) {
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
        var text = message.visiblePrompt
            .components(separatedBy: .newlines)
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
