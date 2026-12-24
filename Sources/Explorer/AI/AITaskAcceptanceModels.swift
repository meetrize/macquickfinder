import Foundation

/// 任务验收类型（应用侧模板 kind）。
enum AITaskAcceptanceKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case htmlDataViz = "html_data_viz"
    case localQuery = "local_query"
    case webPreview = "web_preview"
    case fileMutate = "file_mutate"
    case scriptTool = "script_tool"
    case generic = "generic"

    var id: String { rawValue }
}

enum AITaskAcceptanceStepStatus: String, Codable, Sendable, Equatable {
    case pending
    case running
    case passed
    case failed
    case skipped
}

struct AITaskAcceptanceStep: Identifiable, Equatable, Codable, Sendable {
    var id: String
    var title: String
    var check: String
    var status: AITaskAcceptanceStepStatus
    var detail: String?

    init(
        id: String,
        title: String,
        check: String,
        status: AITaskAcceptanceStepStatus = .pending,
        detail: String? = nil
    ) {
        self.id = id
        self.title = title
        self.check = check
        self.status = status
        self.detail = detail
    }
}

/// 当前会话的任务验收计划（TAP）。
struct AITaskAcceptancePlan: Equatable, Codable, Sendable {
    var goal: String
    var kind: AITaskAcceptanceKind
    var steps: [AITaskAcceptanceStep]
    var round: Int
    var maxRounds: Int
    /// 关联的助手消息（产出 actions 的那条）。
    var relatedAssistantMessageID: UUID?
    /// 验收已通过并做过收尾（一次 synthesize 或明确停跑），禁止再自动续跑。
    var didFinalize: Bool
    /// 达到 `maxRounds` 仍未完成，硬停自动续跑。
    var isExhausted: Bool
    /// 来自引导式流程当前/验收节点的 `verify.rubric`（供 Judge 目标感知；普通 TAP 可空）。
    var acceptanceRubric: String?

    init(
        goal: String,
        kind: AITaskAcceptanceKind,
        steps: [AITaskAcceptanceStep],
        round: Int,
        maxRounds: Int,
        relatedAssistantMessageID: UUID? = nil,
        didFinalize: Bool = false,
        isExhausted: Bool = false,
        acceptanceRubric: String? = nil
    ) {
        self.goal = goal
        self.kind = kind
        self.steps = steps
        self.round = round
        self.maxRounds = maxRounds
        self.relatedAssistantMessageID = relatedAssistantMessageID
        self.didFinalize = didFinalize
        self.isExhausted = isExhausted
        self.acceptanceRubric = acceptanceRubric
    }

    var isComplete: Bool {
        let actionable = steps.filter { $0.id != "done" }
        let coreOK = actionable.allSatisfy { $0.status == .passed || $0.status == .skipped }
        let hasPass = actionable.contains { $0.status == .passed }
        let doneOK = steps.first(where: { $0.id == "done" })?.status == .passed
            || steps.first(where: { $0.id == "done" }) == nil
        return coreOK && hasPass && doneOK
    }

    /// 自动多轮续跑应停止（已收尾 / 轮次耗尽）。
    var blocksAutoContinue: Bool {
        didFinalize || isExhausted
    }

    var hasFailedStep: Bool {
        steps.contains { $0.status == .failed }
    }

    var currentStep: AITaskAcceptanceStep? {
        steps.first { $0.status == .failed }
            ?? steps.first { $0.status == .running || $0.status == .pending }
    }

    mutating func setStatus(
        _ status: AITaskAcceptanceStepStatus,
        forStepID id: String,
        detail: String? = nil
    ) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[index].status = status
        if let detail {
            steps[index].detail = detail
        }
    }

    mutating func markFinalized() {
        didFinalize = true
    }

    mutating func markExhausted(detail: String? = nil) {
        isExhausted = true
        if let detail, let step = currentStep {
            setStatus(step.status, forStepID: step.id, detail: detail)
        }
    }
}

/// 内置模板与说明（设置页 / 自动挂载）。
enum AITaskAcceptanceTemplates {
    static func makePlan(
        kind: AITaskAcceptanceKind,
        goal: String,
        maxRounds: Int,
        relatedAssistantMessageID: UUID? = nil
    ) -> AITaskAcceptancePlan {
        AITaskAcceptancePlan(
            goal: goal,
            kind: kind,
            steps: steps(for: kind),
            round: 0,
            maxRounds: maxRounds,
            relatedAssistantMessageID: relatedAssistantMessageID
        )
    }

    static func steps(for kind: AITaskAcceptanceKind) -> [AITaskAcceptanceStep] {
        switch kind {
        case .htmlDataViz:
            return [
                .init(id: "produce", title: L10n.AI.Acceptance.stepProduceHTML, check: "file_exists"),
                .init(id: "open", title: L10n.AI.Acceptance.stepOpenPreview, check: "open_status_ok"),
                .init(id: "no_error_ui", title: L10n.AI.Acceptance.stepNoErrorUI, check: "page_text_not_match"),
                .init(id: "has_data", title: L10n.AI.Acceptance.stepHasData, check: "page_text_has_signal"),
                .init(id: "done", title: L10n.AI.Acceptance.stepAllowDone, check: "all_prior_passed"),
            ]
        case .localQuery:
            return [
                .init(id: "probe", title: L10n.AI.Acceptance.stepRunProbe, check: "shell_stdout_ok"),
                .init(id: "answer", title: L10n.AI.Acceptance.stepFriendlyAnswer, check: "synthesize_ok"),
            ]
        case .webPreview:
            return [
                .init(id: "open", title: L10n.AI.Acceptance.stepOpenURL, check: "open_status_ok"),
                .init(id: "no_error_ui", title: L10n.AI.Acceptance.stepNoErrorUI, check: "page_text_not_match"),
            ]
        case .fileMutate:
            return [
                .init(id: "mutate", title: L10n.AI.Acceptance.stepMutateOK, check: "mutate_ok"),
                .init(id: "verify", title: L10n.AI.Acceptance.stepOptionalVerify, check: "optional_verify"),
            ]
        case .scriptTool:
            return [
                .init(id: "write", title: L10n.AI.Acceptance.stepProduceScript, check: "file_exists"),
                .init(id: "run", title: L10n.AI.Acceptance.stepRunScript, check: "shell_exit_0"),
            ]
        case .generic:
            return [
                .init(id: "act", title: L10n.AI.Acceptance.stepRunActions, check: "actions_ok"),
                .init(id: "evidence", title: L10n.AI.Acceptance.stepNeedEvidence, check: "has_evidence"),
            ]
        }
    }

    static func kindTitle(_ kind: AITaskAcceptanceKind) -> String {
        switch kind {
        case .htmlDataViz: return L10n.AI.Acceptance.kindHTMLDataViz
        case .localQuery: return L10n.AI.Acceptance.kindLocalQuery
        case .webPreview: return L10n.AI.Acceptance.kindWebPreview
        case .fileMutate: return L10n.AI.Acceptance.kindFileMutate
        case .scriptTool: return L10n.AI.Acceptance.kindScriptTool
        case .generic: return L10n.AI.Acceptance.kindGeneric
        }
    }

    static func kindSummary(_ kind: AITaskAcceptanceKind) -> String {
        switch kind {
        case .htmlDataViz: return L10n.AI.Acceptance.kindHTMLDataVizSummary
        case .localQuery: return L10n.AI.Acceptance.kindLocalQuerySummary
        case .webPreview: return L10n.AI.Acceptance.kindWebPreviewSummary
        case .fileMutate: return L10n.AI.Acceptance.kindFileMutateSummary
        case .scriptTool: return L10n.AI.Acceptance.kindScriptToolSummary
        case .generic: return L10n.AI.Acceptance.kindGenericSummary
        }
    }
}
