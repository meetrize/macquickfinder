import Foundation

/// AI 面板任务模式：决定附件处理策略与默认模型槽位（非 Cursor Agent 工具链）。
enum AIChatMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case ask
    case analyze
    case vision
    case code
    case longContext

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return L10n.AI.Mode.ask
        case .analyze: return L10n.AI.Mode.analyze
        case .vision: return L10n.AI.Mode.vision
        case .code: return L10n.AI.Mode.code
        case .longContext: return L10n.AI.Mode.longContext
        }
    }

    var subtitle: String {
        switch self {
        case .ask: return L10n.AI.Mode.askSubtitle
        case .analyze: return L10n.AI.Mode.analyzeSubtitle
        case .vision: return L10n.AI.Mode.visionSubtitle
        case .code: return L10n.AI.Mode.codeSubtitle
        case .longContext: return L10n.AI.Mode.longContextSubtitle
        }
    }

    var systemImage: String {
        switch self {
        case .ask: return "bubble.left"
        case .analyze: return "doc.text.magnifyingglass"
        case .vision: return "eye"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .longContext: return "text.alignleft"
        }
    }

    /// 模式绑定的默认模型槽；解析失败时回退全局。
    var preferredSlot: AIDefaultSlot {
        switch self {
        case .ask: return .global
        case .analyze: return .longContext
        case .vision: return .vision
        case .code: return .code
        case .longContext: return .longContext
        }
    }
}

struct AIModeSuggestion: Equatable, Sendable {
    var recommended: AIChatMode
    var reason: String
}

/// 本地规则引擎：根据附件与 prompt 建议任务模式（不做二次 LLM 分类）。
enum AIModeAdvisor {
    static func suggest(
        current: AIChatMode,
        prompt: String,
        attachments: [AIPendingAttachment]
    ) -> AIModeSuggestion? {
        let recommended = recommendedMode(prompt: prompt, attachments: attachments)
        guard recommended != current else { return nil }
        return AIModeSuggestion(
            recommended: recommended,
            reason: reason(for: recommended, attachments: attachments, prompt: prompt)
        )
    }

    static func recommendedMode(
        prompt: String,
        attachments: [AIPendingAttachment]
    ) -> AIChatMode {
        let kinds = Set(attachments.map(\.kind))
        let lower = prompt.lowercased()

        if kinds.contains(.image) {
            return .vision
        }
        if isCodeIntent(prompt: lower) {
            return .code
        }
        if kinds.contains(.spreadsheet) || kinds.contains(.pdf) {
            return .analyze
        }
        if kinds.contains(.text) || kinds.contains(.directory) {
            if looksLongForm(prompt: lower, attachments: attachments) {
                return .longContext
            }
            return .analyze
        }
        if looksLongForm(prompt: lower, attachments: attachments) {
            return .longContext
        }
        return .ask
    }

    private static func isCodeIntent(prompt: String) -> Bool {
        if prompt.hasPrefix("/rename") || prompt.contains("/rename") { return true }
        if prompt.hasPrefix("/find-duplicates") || prompt.contains("find-duplicates") { return true }
        let needles = ["重命名", "rename", "脚本", "script", "批量", "refactor", "代码"]
        return needles.contains { prompt.contains($0) }
    }

    private static func looksLongForm(prompt: String, attachments: [AIPendingAttachment]) -> Bool {
        if prompt.count > 1_200 { return true }
        if attachments.count >= 5 { return true }
        let needles = ["长文", "合同", "日志", "全文", "摘要", "summarize", "long"]
        return needles.contains { prompt.contains($0) }
    }

    private static func reason(
        for mode: AIChatMode,
        attachments: [AIPendingAttachment],
        prompt: String
    ) -> String {
        let kinds = Set(attachments.map(\.kind))
        switch mode {
        case .vision:
            return L10n.AI.Mode.reasonVision
        case .code:
            return L10n.AI.Mode.reasonCode
        case .analyze:
            if kinds.contains(.spreadsheet) {
                return L10n.AI.Mode.reasonSpreadsheet
            }
            if kinds.contains(.pdf) {
                return L10n.AI.Mode.reasonPDF
            }
            return L10n.AI.Mode.reasonAnalyze
        case .longContext:
            return L10n.AI.Mode.reasonLong
        case .ask:
            return L10n.AI.Mode.reasonAsk
        }
    }
}
