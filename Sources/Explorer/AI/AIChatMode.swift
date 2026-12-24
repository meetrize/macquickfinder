import Foundation

/// AI 面板任务模式：决定附件处理策略与默认模型槽位（非 Cursor Agent 工具链）。
enum AIChatMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case ask
    case analyze
    case vision
    case code
    case longContext
    /// 引导式流程：规划 → 逐步验收（GWP）。
    case workflow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return L10n.AI.Mode.ask
        case .analyze: return L10n.AI.Mode.analyze
        case .vision: return L10n.AI.Mode.vision
        case .code: return L10n.AI.Mode.code
        case .longContext: return L10n.AI.Mode.longContext
        case .workflow: return L10n.AI.Mode.workflow
        }
    }

    var subtitle: String {
        switch self {
        case .ask: return L10n.AI.Mode.askSubtitle
        case .analyze: return L10n.AI.Mode.analyzeSubtitle
        case .vision: return L10n.AI.Mode.visionSubtitle
        case .code: return L10n.AI.Mode.codeSubtitle
        case .longContext: return L10n.AI.Mode.longContextSubtitle
        case .workflow: return L10n.AI.Mode.workflowSubtitle
        }
    }

    var systemImage: String {
        switch self {
        case .ask: return "bubble.left"
        case .analyze: return "doc.text.magnifyingglass"
        case .vision: return "eye"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .longContext: return "text.alignleft"
        case .workflow: return "point.3.connected.trianglepath.dotted"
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
        case .workflow: return .code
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
        // 交付类任务优先建议「流程」（横幅确认，不静默劫持）。
        if isWorkflowIntent(prompt: lower) {
            return .workflow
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

    private static func isWorkflowIntent(prompt: String) -> Bool {
        let strong = [
            "做一个网站", "做个网站", "做一个网页", "做个网页", "做一个页面", "做个页面",
            "写一个网页", "写个网页", "写一个网站", "写个网站", "写一个html", "写个html",
            "单文件 html", "单文件html", "数据可视化", "仪表盘",
            "端到端", "部署并", "交付 url", "交付url", "上线并验收",
            "build a website", "build a webpage", "create a webpage", "create a website",
            "make a website", "make a webpage", "end-to-end", "data viz", "dashboard page",
        ]
        if strong.contains(where: { prompt.contains($0) }) { return true }

        let makers = ["做", "写", "生成", "开发", "build", "create", "make"]
        let deliverables = ["网页", "网站", "html", "htm", "页面", "仪表盘", "dashboard", "landing"]
        let hasMaker = makers.contains { prompt.contains($0) }
        let hasDeliverable = deliverables.contains { prompt.contains($0) }
        if hasMaker && hasDeliverable { return true }

        if (prompt.contains("验收") || prompt.contains("交付") || prompt.contains("deploy"))
            && hasDeliverable {
            return true
        }
        return false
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
        case .workflow:
            return L10n.AI.Mode.reasonWorkflow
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
