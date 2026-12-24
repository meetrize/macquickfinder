import AppKit
import Combine
import Foundation
import FileList

/// AI 面板会话状态与发送编排。
///
/// - 面板 / 本窗入口：每 Explorer 窗口一份（`makeWindowScoped()`），经 `ActiveWindowAICenter` 注册。
/// - `shared`：仅作无窗口时的兜底，以及设置页读写 UserDefaults 偏好；**禁止**再作为多窗 AI 面板的 UI 状态源。
@MainActor
final class AIChatController: ObservableObject {
    static let shared = AIChatController(
        sessions: AISessionStore.shared,
        providers: AIProviderStore.shared,
        skills: SkillStore.shared,
        webResearch: WebResearchStore.shared,
        bootstrap: .none
    )

    /// 新 Explorer 窗口：空工作区（无活跃会话），首次发送 / 加附件时 `ensureSession` 建新会话。
    static func makeWindowScoped() -> AIChatController {
        AIChatController(
            sessions: AISessionStore.shared,
            providers: AIProviderStore.shared,
            skills: SkillStore.shared,
            webResearch: WebResearchStore.shared,
            bootstrap: .emptyWorkspace
        )
    }

    enum Bootstrap {
        /// 不选中任何会话（设置页 / 兜底）。
        case none
        /// 新窗口：独立空工作区，不继承他窗活跃会话。
        case emptyWorkspace
    }

    @Published private(set) var activeSessionID: UUID?
    /// UI 滚动到指定消息（进程管理器跳转提示词）。
    @Published var scrollToMessageID: UUID?
    @Published var draft: String = ""
    @Published private(set) var pendingAttachments: [AIPendingAttachment] = []
    @Published private(set) var isStreaming = false
    @Published var errorMessage: String?
    @Published var warningMessage: String?
    /// 短暂提示（如自动切换模式），由 UI 以消息框展示并自动消失。
    @Published private(set) var toastMessage: String?
    @Published private(set) var streamingAssistantID: UUID?
    /// 当前流式回复的思考预览（有长度上限，不落盘；结束后清空）。
    @Published private(set) var streamingReasoningPreview: String = ""
    /// 本次流式开始时间（用于「思考中」等待态计时）。
    @Published private(set) var streamStartedAt: Date?
    private var toastDismissTask: Task<Void, Never>?
    @Published var chatMode: AIChatMode {
        didSet {
            UserDefaults.standard.set(chatMode.rawValue, forKey: AppPreferences.AI.lastChatMode)
            objectWillChange.send()
        }
    }
    @Published private(set) var modeSuggestion: AIModeSuggestion?
    private var suppressPreferenceBroadcast = false

    @Published var autoSwitchChatMode: Bool {
        didSet {
            UserDefaults.standard.set(autoSwitchChatMode, forKey: AppPreferences.AI.autoSwitchChatMode)
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 应用「应用建议」前是否需要确认；关闭后自动应用且跳过批量确认。
    @Published var requireActionApproval: Bool {
        didSet {
            UserDefaults.standard.set(requireActionApproval, forKey: AppPreferences.AI.requireActionApproval)
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 写入覆盖等文件变更是否需要确认；关闭后直接覆盖/执行，不再询问。
    @Published var requireFileOpApproval: Bool {
        didSet {
            UserDefaults.standard.set(requireFileOpApproval, forKey: AppPreferences.AI.requireFileOpApproval)
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 任务验收闭环（TAP）：采证失败则续跑，设置页可关。
    @Published var taskAcceptanceEnabled: Bool {
        didSet {
            UserDefaults.standard.set(taskAcceptanceEnabled, forKey: AppPreferences.AI.taskAcceptanceEnabled)
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 本机结果自动续跑轮次上限（设置页滑条；默认 8，范围 1…40）。
    @Published var taskAcceptanceMaxRounds: Int {
        didSet {
            let clamped = min(Self.maxConfigurableVerifyRounds, max(1, taskAcceptanceMaxRounds))
            if clamped != taskAcceptanceMaxRounds {
                taskAcceptanceMaxRounds = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: AppPreferences.AI.taskAcceptanceMaxRounds)
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// TAP 弱证据时附加 HTML 预览截图，走 Vision 槽模型 Judge（默认关）。
    @Published var taskAcceptanceVisionEnabled: Bool {
        didSet {
            UserDefaults.standard.set(
                taskAcceptanceVisionEnabled,
                forKey: AppPreferences.AI.taskAcceptanceVisionEnabled
            )
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 流程规划完成后是否跳过确认卡直接执行（默认 false）。
    @Published var workflowAutoStartAfterPlan: Bool {
        didSet {
            UserDefaults.standard.set(
                workflowAutoStartAfterPlan,
                forKey: AppPreferences.AI.workflowAutoStartAfterPlan
            )
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 新流程 Run 默认推进方式（自动连跑 / 每步手动；与「规划后自动开始」正交）。
    @Published var workflowDefaultAdvanceMode: AIWorkflowAdvanceMode {
        didSet {
            UserDefaults.standard.set(
                workflowDefaultAdvanceMode.rawValue,
                forKey: AppPreferences.AI.workflowDefaultAdvanceMode
            )
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 规划时优先规则库命中（默认 true；未写入时视为 true）。
    @Published var workflowPreferRuleLibrary: Bool {
        didSet {
            UserDefaults.standard.set(
                workflowPreferRuleLibrary,
                forKey: AppPreferences.AI.workflowPreferRuleLibrary
            )
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 流程成功后自动写入规则库（默认 false）。
    @Published var workflowAutoSaveOnSuccess: Bool {
        didSet {
            UserDefaults.standard.set(
                workflowAutoSaveOnSuccess,
                forKey: AppPreferences.AI.workflowAutoSaveOnSuccess
            )
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 规则库匹配阈值 0…1。
    @Published var workflowRuleMatchThreshold: Double {
        didSet {
            let clamped = min(1, max(0, workflowRuleMatchThreshold))
            if clamped != workflowRuleMatchThreshold {
                workflowRuleMatchThreshold = clamped
                return
            }
            UserDefaults.standard.set(
                clamped,
                forKey: AppPreferences.AI.workflowRuleMatchThreshold
            )
            guard !suppressPreferenceBroadcast else { return }
            ActiveWindowAICenter.postPreferencesDidChange()
        }
    }
    /// 当前会话可见的任务验收进度。
    @Published private(set) var activeAcceptancePlan: AITaskAcceptancePlan? {
        didSet {
            if !isRestoringSessionGuidance {
                persistGuidanceToActiveSession()
            }
        }
    }
    /// 流程模式会话态（与验收面板同生命周期；完整 Run 见 GWP-04）。
    @Published private(set) var activeGuidedWorkflowRun: AIGuidedWorkflowRun? {
        didSet {
            if !isRestoringSessionGuidance {
                persistGuidanceToActiveSession()
            }
        }
    }
    /// 从会话磁盘快照恢复引导态时抑制回写，避免抖动。
    private var isRestoringSessionGuidance = false
    /// 规划进行中（进度卡展示）。
    @Published private(set) var isPlanningGuidedWorkflow = false
    /// 规则库多候选（确认卡可切换）。
    @Published private(set) var workflowRuleMatches: [AIWorkflowRuleMatch] = []
    @Published private(set) var selectedWorkflowRuleMatchID: UUID?
    /// 成功后提示保存到规则库。
    @Published private(set) var workflowSavePromptVisible = false
    private var workflowPlanTask: Task<Void, Never>?
    private var deferredWorkflowContext: DeferredSend?
    private var didOfferWorkflowSaveForRunID: UUID?
    /// 流程自动续步用的工作区上下文（确认执行后仍保留）。
    private var lastWorkflowCwd: String = ""
    private var lastWorkflowSelectedPaths: [String] = []
    /// 取消待发 `continueGuidedWorkflow`（切手动 / 暂停时递增）。
    private var workflowContinueGeneration: UInt = 0

    /// 全局验收开启，或流程模式 / 未结束的流程 Run 时强制验收。
    var isTaskAcceptanceEffectivelyEnabled: Bool {
        if taskAcceptanceEnabled { return true }
        if chatMode == .workflow { return true }
        if let run = activeGuidedWorkflowRun, run.phase.keepsForcedAcceptance { return true }
        return false
    }

    /// AI 面板内联文件确认（覆盖等）；替代应用级 NSAlert。
    struct InlineFileOpConfirmation: Equatable {
        enum Kind: Equatable {
            case overwrite
        }

        let kind: Kind
        let fileName: String
        let path: String
        let relatedAssistantMessageID: UUID?
    }

    @Published private(set) var pendingFileOpConfirmation: InlineFileOpConfirmation?
    private var fileOpConfirmationContinuation: CheckedContinuation<Bool, Never>?
    /// Skills 意图推荐条（suggest / auto 低置信回退）。
    @Published private(set) var skillSuggestion: SkillSuggestion?
    /// 正在进行「意图 + 目录关键词 → AI 判定」专用轮。
    @Published private(set) var isMatchingSkills = false
    /// 本轮将注入 / 已自动挂载的 skill id（芯片展示）。
    @Published private(set) var pendingSkillIDs: [String] = []
    /// 面板手动选中的模型；`nil` 表示跟随当前任务模式的默认槽。
    @Published private(set) var modelOverride: AIModelRef?
    /// 会话级联网模式（芯片）；设置门控为 off 时出站仍被掐断。
    @Published var webResearchMode: WebResearchMode = .off
    /// 检索进行中状态文案（搜索中 / 读页中）。
    @Published private(set) var webResearchStatus: String?
    /// 助手消息对应的网页来源（会话内；不进历史 JSON）。
    @Published private(set) var webSourcesByAssistantID: [UUID: [AIToolSource]] = [:]
    /// 助手消息对应的检索路径（级联层尝试记录；会话内）。
    @Published private(set) var webPathByAssistantID: [UUID: [WebResearchPathTrace]] = [:]
    /// 助手消息对应的 Deep 研究包。
    @Published private(set) var deepPacketsByAssistantID: [UUID: DeepResearchPacket] = [:]
    /// Deep 模式建议横幅（suggest / auto 低置信）。
    @Published private(set) var deepResearchSuggestion: DeepResearchSuggestion?

    let sessions: AISessionStore
    let providers: AIProviderStore
    let skills: SkillStore
    let webResearch: WebResearchStore

    private var streamTask: Task<Void, Never>?
    private var deferredSend: DeferredSend?
    private var skillPrepareTask: Task<Void, Never>?

    private struct DeferredSend {
        var cwd: String
        var selectedPaths: [String]
        var skipPrivacyPrompt: Bool
    }

    init(
        sessions: AISessionStore,
        providers: AIProviderStore,
        skills: SkillStore,
        webResearch: WebResearchStore,
        bootstrap: Bootstrap = .none
    ) {
        self.sessions = sessions
        self.providers = providers
        self.skills = skills
        self.webResearch = webResearch
        self.webResearchMode = webResearch.gate == .off ? .off : webResearch.defaultMode
        if let raw = UserDefaults.standard.string(forKey: AppPreferences.AI.lastChatMode),
           let mode = AIChatMode(rawValue: raw) {
            self.chatMode = mode
        } else {
            self.chatMode = .ask
        }
        // 先写入属性，避免 didSet 在 init 完成前广播。
        self.autoSwitchChatMode = UserDefaults.standard.bool(forKey: AppPreferences.AI.autoSwitchChatMode)
        if UserDefaults.standard.object(forKey: AppPreferences.AI.requireActionApproval) == nil {
            self.requireActionApproval = true
        } else {
            self.requireActionApproval = UserDefaults.standard.bool(
                forKey: AppPreferences.AI.requireActionApproval
            )
        }
        if UserDefaults.standard.object(forKey: AppPreferences.AI.requireFileOpApproval) == nil {
            self.requireFileOpApproval = true
        } else {
            self.requireFileOpApproval = UserDefaults.standard.bool(
                forKey: AppPreferences.AI.requireFileOpApproval
            )
        }
        if UserDefaults.standard.object(forKey: AppPreferences.AI.taskAcceptanceEnabled) == nil {
            self.taskAcceptanceEnabled = true
        } else {
            self.taskAcceptanceEnabled = UserDefaults.standard.bool(
                forKey: AppPreferences.AI.taskAcceptanceEnabled
            )
        }
        let storedRounds = UserDefaults.standard.integer(forKey: AppPreferences.AI.taskAcceptanceMaxRounds)
        self.taskAcceptanceMaxRounds = storedRounds > 0 ? storedRounds : Self.maxPreviewVerifyAutoRounds
        self.taskAcceptanceVisionEnabled = UserDefaults.standard.bool(
            forKey: AppPreferences.AI.taskAcceptanceVisionEnabled
        )
        self.workflowAutoStartAfterPlan = UserDefaults.standard.bool(
            forKey: AppPreferences.AI.workflowAutoStartAfterPlan
        )
        if let raw = UserDefaults.standard.string(forKey: AppPreferences.AI.workflowDefaultAdvanceMode),
           let mode = AIWorkflowAdvanceMode(rawValue: raw) {
            self.workflowDefaultAdvanceMode = mode
        } else {
            self.workflowDefaultAdvanceMode = .automatic
        }
        if UserDefaults.standard.object(forKey: AppPreferences.AI.workflowPreferRuleLibrary) == nil {
            self.workflowPreferRuleLibrary = true
        } else {
            self.workflowPreferRuleLibrary = UserDefaults.standard.bool(
                forKey: AppPreferences.AI.workflowPreferRuleLibrary
            )
        }
        self.workflowAutoSaveOnSuccess = UserDefaults.standard.bool(
            forKey: AppPreferences.AI.workflowAutoSaveOnSuccess
        )
        let storedThreshold = UserDefaults.standard.double(
            forKey: AppPreferences.AI.workflowRuleMatchThreshold
        )
        self.workflowRuleMatchThreshold = storedThreshold > 0 ? storedThreshold : 0.25
        switch bootstrap {
        case .none, .emptyWorkspace:
            activeSessionID = nil
        }
        // 冷启动：磁盘里的历史建议一律视为已放弃，禁止自动执行。
        abandonHistoricalActionAutoApply()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.abandonAllPendingActionTasks()
            }
        }
        NotificationCenter.default.addObserver(
            forName: .aiChatPreferencesDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reloadPreferencesFromDefaults()
            }
        }
    }

    /// 设置页或其它实例改写 UserDefaults 后，同步本窗缓存的偏好，避免多窗各持一份旧值。
    private func reloadPreferencesFromDefaults() {
        let nextAuto = UserDefaults.standard.bool(forKey: AppPreferences.AI.autoSwitchChatMode)
        let nextApproval: Bool = {
            if UserDefaults.standard.object(forKey: AppPreferences.AI.requireActionApproval) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: AppPreferences.AI.requireActionApproval)
        }()
        let nextFileOpApproval: Bool = {
            if UserDefaults.standard.object(forKey: AppPreferences.AI.requireFileOpApproval) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: AppPreferences.AI.requireFileOpApproval)
        }()
        let nextAcceptanceEnabled: Bool = {
            if UserDefaults.standard.object(forKey: AppPreferences.AI.taskAcceptanceEnabled) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: AppPreferences.AI.taskAcceptanceEnabled)
        }()
        let storedRounds = UserDefaults.standard.integer(forKey: AppPreferences.AI.taskAcceptanceMaxRounds)
        let nextRounds = storedRounds > 0 ? storedRounds : Self.maxPreviewVerifyAutoRounds
        let nextVision = UserDefaults.standard.bool(
            forKey: AppPreferences.AI.taskAcceptanceVisionEnabled
        )
        let nextWorkflowAuto = UserDefaults.standard.bool(
            forKey: AppPreferences.AI.workflowAutoStartAfterPlan
        )
        let nextAdvanceMode: AIWorkflowAdvanceMode = {
            if let raw = UserDefaults.standard.string(forKey: AppPreferences.AI.workflowDefaultAdvanceMode),
               let mode = AIWorkflowAdvanceMode(rawValue: raw) {
                return mode
            }
            return .automatic
        }()
        let nextPreferRules: Bool = {
            if UserDefaults.standard.object(forKey: AppPreferences.AI.workflowPreferRuleLibrary) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: AppPreferences.AI.workflowPreferRuleLibrary)
        }()
        let nextAutoSave = UserDefaults.standard.bool(
            forKey: AppPreferences.AI.workflowAutoSaveOnSuccess
        )
        let storedThreshold = UserDefaults.standard.double(
            forKey: AppPreferences.AI.workflowRuleMatchThreshold
        )
        let nextThreshold = storedThreshold > 0 ? storedThreshold : 0.25
        suppressPreferenceBroadcast = true
        defer { suppressPreferenceBroadcast = false }
        if autoSwitchChatMode != nextAuto {
            autoSwitchChatMode = nextAuto
        }
        if requireActionApproval != nextApproval {
            requireActionApproval = nextApproval
        }
        if requireFileOpApproval != nextFileOpApproval {
            requireFileOpApproval = nextFileOpApproval
        }
        if taskAcceptanceEnabled != nextAcceptanceEnabled {
            taskAcceptanceEnabled = nextAcceptanceEnabled
        }
        if taskAcceptanceMaxRounds != nextRounds {
            taskAcceptanceMaxRounds = nextRounds
        }
        if taskAcceptanceVisionEnabled != nextVision {
            taskAcceptanceVisionEnabled = nextVision
        }
        if workflowAutoStartAfterPlan != nextWorkflowAuto {
            workflowAutoStartAfterPlan = nextWorkflowAuto
        }
        if workflowDefaultAdvanceMode != nextAdvanceMode {
            workflowDefaultAdvanceMode = nextAdvanceMode
        }
        if workflowPreferRuleLibrary != nextPreferRules {
            workflowPreferRuleLibrary = nextPreferRules
        }
        if workflowAutoSaveOnSuccess != nextAutoSave {
            workflowAutoSaveOnSuccess = nextAutoSave
        }
        if abs(workflowRuleMatchThreshold - nextThreshold) > 0.000_1 {
            workflowRuleMatchThreshold = nextThreshold
        }
    }

    func clearAcceptancePlan() {
        workflowPlanTask?.cancel()
        workflowPlanTask = nil
        isPlanningGuidedWorkflow = false
        deferredWorkflowContext = nil
        workflowRuleMatches = []
        selectedWorkflowRuleMatchID = nil
        workflowSavePromptVisible = false
        didOfferWorkflowSaveForRunID = nil
        activeAcceptancePlan = nil
        activeGuidedWorkflowRun = nil
        persistGuidanceToActiveSession()
    }

    /// 把当前流程 / 验收写入活动会话，便于历史切换后恢复侧栏。
    func persistGuidanceToActiveSession() {
        guard let id = activeSessionID, var session = sessions.session(id: id) else { return }
        let runChanged = session.guidedWorkflowRun != activeGuidedWorkflowRun
        let planChanged = session.acceptancePlan != activeAcceptancePlan
        guard runChanged || planChanged else { return }
        session.guidedWorkflowRun = activeGuidedWorkflowRun
        session.acceptancePlan = activeAcceptancePlan
        session.updatedAt = Date()
        sessions.upsert(session)
    }

    /// 从会话快照恢复侧栏内容（无则清空当前内存态）。
    func restoreGuidanceFromSession(id: UUID) {
        let session = sessions.session(id: id)
        isRestoringSessionGuidance = true
        defer { isRestoringSessionGuidance = false }
        workflowPlanTask?.cancel()
        workflowPlanTask = nil
        isPlanningGuidedWorkflow = false
        deferredWorkflowContext = nil
        workflowRuleMatches = []
        selectedWorkflowRuleMatchID = nil
        workflowSavePromptVisible = false
        didOfferWorkflowSaveForRunID = nil
        var restoredRun = session?.guidedWorkflowRun
        // 历史快照里可能残留「上游已绿、下游仍 blocked」；恢复时解冻一次。
        if var run = restoredRun, run.definition != nil {
            run.unlockReadyNodes()
            if run.currentNodeID == nil
                || (run.nodeStatuses[run.currentNodeID ?? ""] == .blocked)
                || (run.nodeStatuses[run.currentNodeID ?? ""] == .passed) {
                run.currentNodeID = run.firstReadyNodeID
            }
            if run.phase == .repairLoop,
               run.nodeStatuses.values.contains(where: { $0 == .ready || $0 == .running }) {
                run.phase = .running
            }
            restoredRun = run
        }
        activeGuidedWorkflowRun = restoredRun
        activeAcceptancePlan = session?.acceptancePlan
        if restoredRun != nil {
            projectWorkflowRunToAcceptancePlan()
        }
    }

    /// 流程模式用户新发送时挂载 Run，使全局关闭验收时仍强制走 TAP。
    func beginGuidedWorkflowRunIfNeeded(goalHint: String?) {
        guard chatMode == .workflow else { return }
        let trimmed = goalHint?.trimmingCharacters(in: .whitespacesAndNewlines)
        let goal = (trimmed?.isEmpty == false) ? trimmed : nil
        if var existing = activeGuidedWorkflowRun {
            if existing.goalHint == nil, let goal {
                existing.goalHint = goal
                activeGuidedWorkflowRun = existing
            }
            return
        }
        activeGuidedWorkflowRun = AIGuidedWorkflowRun(
            phase: .planning,
            goalHint: goal,
            advanceMode: workflowDefaultAdvanceMode
        )
    }

    /// 用本机结果刷新 / 创建 TAP，并可能改写续跑策略。
    @discardableResult
    func updateAcceptancePlan(
        from parsed: AILocalActionResultParser.Parsed,
        relatedAssistantMessageID: UUID?,
        goalHint: String? = nil
    ) -> AITaskAcceptancePlan? {
        guard isTaskAcceptanceEffectivelyEnabled else { return activeAcceptancePlan }

        // 引导式流程：按节点图推进，再投影为 TAP（复用进度/Judge 挂载）。
        if var run = activeGuidedWorkflowRun, run.definition != nil {
            let priorPhase = run.phase
            AIWorkflowNodeEvaluator.apply(parsed: parsed, to: &run)
            if let definition = run.definition {
                var projected = AIWorkflowTAPProjector.makePlan(
                    from: definition,
                    nodeStatuses: run.nodeStatuses,
                    maxRounds: taskAcceptanceMaxRounds,
                    relatedAssistantMessageID: relatedAssistantMessageID
                        ?? activeAcceptancePlan?.relatedAssistantMessageID,
                    currentNodeID: run.currentNodeID
                )
                projected.round = (activeAcceptancePlan?.round ?? 0) + 1
                if run.phase == .completed {
                    projected.markFinalized()
                }
                if run.phase == .exhausted {
                    projected.markExhausted(detail: "workflow_exhausted")
                }
                activeAcceptancePlan = projected
            }
            activeGuidedWorkflowRun = run
            if run.phase == .completed, priorPhase != .completed {
                handleGuidedWorkflowCompleted(run)
            } else if run.phase == .exhausted || run.phase == .cancelled {
                archiveGuidedWorkflowSnapshot(run)
            }
            return activeAcceptancePlan
        }

        var plan = activeAcceptancePlan
        if plan == nil, let kind = AITaskAcceptanceEvaluator.inferKind(from: parsed) {
            let trimmedGoal = goalHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let goal = trimmedGoal.isEmpty ? L10n.AI.Acceptance.defaultGoal : trimmedGoal
            plan = AITaskAcceptanceTemplates.makePlan(
                kind: kind,
                goal: goal,
                maxRounds: taskAcceptanceMaxRounds,
                relatedAssistantMessageID: relatedAssistantMessageID
            )
        }
        guard var current = plan else { return nil }
        if let relatedAssistantMessageID {
            current.relatedAssistantMessageID = relatedAssistantMessageID
        }
        current.maxRounds = taskAcceptanceMaxRounds
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &current)
        activeAcceptancePlan = current
        return current
    }

    /// 写入覆盖等：在 AI 对话内询问；返回是否继续。
    func awaitFileOpConfirmation(
        kind: InlineFileOpConfirmation.Kind,
        fileName: String,
        path: String,
        relatedAssistantMessageID: UUID?
    ) async -> Bool {
        // 若已有挂起确认，先拒绝旧的，避免 continuation 泄漏。
        if fileOpConfirmationContinuation != nil {
            resolveFileOpConfirmation(false)
        }
        pendingFileOpConfirmation = InlineFileOpConfirmation(
            kind: kind,
            fileName: fileName,
            path: path,
            relatedAssistantMessageID: relatedAssistantMessageID
        )
        return await withCheckedContinuation { continuation in
            fileOpConfirmationContinuation = continuation
        }
    }

    func resolveFileOpConfirmation(_ allow: Bool) {
        pendingFileOpConfirmation = nil
        let cont = fileOpConfirmationContinuation
        fileOpConfirmationContinuation = nil
        cont?.resume(returning: allow)
    }

    var activeSession: AIChatSession? {
        guard let activeSessionID else { return nil }
        return sessions.session(id: activeSessionID)
    }

    var activeMessages: [AIChatMessage] {
        activeSession?.messages ?? []
    }

    var modelLabel: String {
        if let pair = effectiveModelPair {
            return pair.1.displayName
        }
        return L10n.AI.Chat.noModel
    }

    var modelSubtitleLabel: String {
        guard let pair = effectiveModelPair else { return "" }
        return pair.0.displayName
    }

    /// 当前发送将使用的供应商 + 模型。
    var effectiveModelPair: (AIProviderConfig, AIModelConfig)? {
        if let modelOverride, let pair = providers.lookup(modelOverride) {
            return pair
        }
        return providers.resolvedModel(for: chatMode.preferredSlot)
            ?? providers.resolvedModel(for: .global)
    }

    var effectiveModelRef: AIModelRef? {
        guard let pair = effectiveModelPair else { return nil }
        return AIModelRef(providerID: pair.0.id, modelConfigID: pair.1.id)
    }

    var canSend: Bool {
        let hasText = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (hasText || !pendingAttachments.isEmpty) && !isStreaming
    }

    /// 本机结果自动追问默认值（失败修复 + 成功解读 + 变更后续步共用）。
    static let maxPreviewVerifyAutoRounds = 8
    /// 设置页滑条上限。
    static let maxConfigurableVerifyRounds = 40

    /// 当前会话已自动追问次数（达上限后停在手动按钮）。
    @Published private(set) var previewVerifyAutoRound: Int = 0
    /// 已用尽自动追问，UI 可提示「已自动重试 N 次」。
    @Published private(set) var didExhaustPreviewVerifyAutoRounds: Bool = false
    /// 已自动跟进过的 localAction，防止同结果重入。
    private var autoContinuedLocalActionIDs: Set<UUID> = []

    /// 本机结果跟进意图：修复失败 / 成功解读 / 变更后续步。
    enum LocalActionContinueKind: Equatable, Sendable {
        case repair
        case synthesize
        case advance
    }

    /// 自动续跑额度：始终跟设置页滑条（`taskAcceptanceMaxRounds`）。
    var effectivePreviewVerifyMaxRounds: Int {
        taskAcceptanceMaxRounds
    }

    /// 自动续跑仍在额度内（可能正在排队/流式中）——此时不应再露手动「继续」。
    var isLocalActionAutoContinueInFlight: Bool {
        previewVerifyAutoRound > 0 && !didExhaustPreviewVerifyAutoRounds
    }

    func didAutoContinueLocalAction(_ messageID: UUID) -> Bool {
        autoContinuedLocalActionIDs.contains(messageID)
    }

    /// 将「应用建议」的本机执行摘要写入当前会话（`localAction`，非用户泡）。
    func appendActionResultSummary(
        _ summary: String,
        relatedAssistantMessageID: UUID?,
        status: AILocalActionStatus,
        cwd: String = "",
        selectedPaths: [String] = [],
        allowAutoVerifyContinue: Bool = false
    ) {
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let sessionID = activeSessionID else { return }
        let wrapped = L10n.AI.Actions.resultSummaryPrefix + "\n\n" + trimmed
        let message = AIChatMessage(
            role: .localAction,
            content: wrapped,
            displayPrompt: wrapped,
            contextMeta: nil,
            relatedAssistantMessageID: relatedAssistantMessageID,
            localActionStatus: status
        )
        sessions.appendMessage(message, to: sessionID)

        let parsed = AILocalActionResultParser.parse(
            content: wrapped,
            messageStatus: status
        )
        let acceptance = updateAcceptancePlan(
            from: parsed,
            relatedAssistantMessageID: relatedAssistantMessageID
        )

        guard allowAutoVerifyContinue, !isStreaming else { return }
        guard !autoContinuedLocalActionIDs.contains(message.id) else { return }

        // 已收尾 / 轮次耗尽：不再自动续跑。
        if let plan = acceptance, plan.blocksAutoContinue {
            if plan.isExhausted {
                didExhaustPreviewVerifyAutoRounds = true
            } else {
                // 验收通过收尾：清零自动轮次，允许用户新开任务。
                previewVerifyAutoRound = 0
                didExhaustPreviewVerifyAutoRounds = false
            }
            return
        }
        if var plan = acceptance, plan.round > plan.maxRounds, !plan.isComplete {
            plan.markExhausted(detail: "max_rounds")
            activeAcceptancePlan = plan
            didExhaustPreviewVerifyAutoRounds = true
            previewVerifyAutoRound = max(previewVerifyAutoRound, effectivePreviewVerifyMaxRounds)
            return
        }

        // 证据模糊时先走短 Judge，再决定 repair / synthesize / advance。
        if isTaskAcceptanceEffectivelyEnabled,
           let plan = acceptance,
           AITaskAcceptanceJudge.shouldInvoke(plan: plan, parsed: parsed) {
            scheduleLocalActionContinue(
                message: message,
                cwd: cwd,
                selectedPaths: selectedPaths
            ) {
                await self.runAcceptanceJudgeThenContinue(
                    message: message,
                    parsed: parsed,
                    cwd: cwd,
                    selectedPaths: selectedPaths
                )
            }
            return
        }

        guard let followKind = resolveLocalActionContinueKind(
            parsed: parsed,
            acceptance: acceptance
        ) else {
            previewVerifyAutoRound = 0
            didExhaustPreviewVerifyAutoRounds = false
            return
        }
        if followKind == .synthesize, var plan = acceptance, plan.isComplete {
            plan.markFinalized()
            activeAcceptancePlan = plan
        }
        scheduleLocalActionContinue(
            message: message,
            cwd: cwd,
            selectedPaths: selectedPaths
        ) {
            self.continueFromLocalActionResult(
                message,
                cwd: cwd,
                selectedPaths: selectedPaths,
                isAutomatic: true,
                kind: followKind
            )
        }
    }

    /// 根据解析结果与 TAP 决定续跑意图；无需续跑时返回 nil。
    func resolveLocalActionContinueKind(
        parsed: AILocalActionResultParser.Parsed,
        acceptance: AITaskAcceptancePlan?
    ) -> LocalActionContinueKind? {
        // 已收尾或轮次耗尽：硬停，避免「修历史 bug」无限多轮。
        if let acceptance, acceptance.blocksAutoContinue {
            return nil
        }
        if let acceptance, acceptance.round > acceptance.maxRounds, !acceptance.isComplete {
            return nil
        }
        // 引导式流程：required 节点未齐时禁止 synthesize 收工。
        if let run = activeGuidedWorkflowRun, run.definition != nil, !run.allowsSynthesize {
            if run.phase == .repairLoop || parsed.needsAIIntervention {
                return .repair
            }
            if parsed.needsWorkflowContinue || parsed.blocks.contains(where: {
                ($0.kind == .write || $0.kind == .other) && $0.outcome == .ok
            }) {
                return .advance
            }
            // 落入下方通用分支前，挡住「未完成却 synthesize」。
        }

        let hasMutateOK = parsed.blocks.contains {
            ($0.kind == .write || $0.kind == .other) && $0.outcome == .ok
        }
        let hasOpenInMessage = parsed.blocks.contains { $0.kind == .open }
        let hasShellInMessage = parsed.blocks.contains { $0.kind == .shell }
        let openOKInMessage = parsed.blocks.contains {
            $0.kind == .open && ($0.outcome == .ok || $0.outcome == .needsAttention)
        }
        let planOpenPassed = acceptance?.steps.contains {
            $0.id == "open" && $0.status == .passed
        } == true
        let isMutateOnlyMessage = hasMutateOK && !hasOpenInMessage && !hasShellInMessage

        // 仅当本条消息含 open/shell/干预证据时才 repair；勿用「计划里残留失败」卡住后续纯 write。
        if parsed.needsAIIntervention {
            let onlyUnavailable = parsed.attentionReasons.allSatisfy {
                $0.lowercased().contains("page_text: unavailable")
            }
            if !(onlyUnavailable && openOKInMessage && acceptance?.kind == .htmlDataViz) {
                return .repair
            }
        }
        if let acceptance,
           (hasOpenInMessage || hasShellInMessage),
           AITaskAcceptanceJudge.isHardFailure(plan: acceptance, parsed: parsed) {
            return .repair
        }
        if let acceptance,
           (hasOpenInMessage || hasShellInMessage),
           acceptance.steps.contains(where: { $0.status == .failed && $0.id != "has_data" }) {
            return .repair
        }

        if acceptance?.isComplete == true {
            if acceptance?.didFinalize == true {
                return nil
            }
            if let run = activeGuidedWorkflowRun, run.definition != nil, !run.allowsSynthesize {
                return .advance
            }
            if parsed.needsObservationSynthesis || acceptance?.kind == .htmlDataViz {
                return .synthesize
            }
            return nil
        }

        // HTML 可视化：尚未 open → advance；已 open 未完成 → 等 Judge（勿 blind synthesize）。
        if acceptance?.kind == .htmlDataViz {
            if !planOpenPassed && !openOKInMessage {
                if hasMutateOK || parsed.needsWorkflowContinue {
                    return .advance
                }
            } else {
                return nil
            }
        }

        // 纯 mutate 成功：停止自动续跑并清零轮次（新阶段），禁止因旧验收失败继续 repair。
        if isMutateOnlyMessage {
            return nil
        }
        if parsed.needsWorkflowContinue {
            return .advance
        }
        if parsed.needsObservationSynthesis {
            return .synthesize
        }
        return nil
    }

    private func scheduleLocalActionContinue(
        message: AIChatMessage,
        cwd: String,
        selectedPaths: [String],
        body: @escaping @MainActor () async -> Void
    ) {
        if previewVerifyAutoRound < effectivePreviewVerifyMaxRounds {
            previewVerifyAutoRound += 1
            didExhaustPreviewVerifyAutoRounds = false
            autoContinuedLocalActionIDs.insert(message.id)
            Task { @MainActor in
                await body()
            }
        } else {
            didExhaustPreviewVerifyAutoRounds = true
        }
    }

    /// 开启 Vision 验收且存在本地 HTML 时，离屏截图作为 Judge 附图。
    private func prepareAcceptanceVisionImage(
        for parsed: AILocalActionResultParser.Parsed
    ) async -> AIChatImagePayload? {
        guard isTaskAcceptanceEffectivelyEnabled, taskAcceptanceVisionEnabled else { return nil }
        guard let vision = providers.resolvedModel(for: .vision),
              vision.1.capabilities.contains(.vision)
        else { return nil }
        guard let htmlURL = AITaskAcceptanceVision.htmlFileURL(from: parsed) else { return nil }
        return await AITaskAcceptanceVision.capturePreviewImage(fileURL: htmlURL)
    }

    /// 短 Judge → 更新 TAP → 再续跑。
    private func runAcceptanceJudgeThenContinue(
        message: AIChatMessage,
        parsed: AILocalActionResultParser.Parsed,
        cwd: String,
        selectedPaths: [String]
    ) async {
        guard var plan = activeAcceptancePlan else {
            continueFromLocalActionResult(
                message,
                cwd: cwd,
                selectedPaths: selectedPaths,
                isAutomatic: true,
                kind: .repair
            )
            return
        }

        let verdict: AITaskAcceptanceJudgeVerdict
        let previewImage = await prepareAcceptanceVisionImage(for: parsed)
        let pair: (AIProviderConfig, AIModelConfig)? = {
            if previewImage != nil,
               let vision = providers.resolvedModel(for: .vision),
               vision.1.capabilities.contains(.vision) {
                return vision
            }
            return effectiveModelPair
        }()
        if let pair {
            let apiKey = providers.apiKey(for: pair.0.id)
            verdict = await AITaskAcceptanceJudge.evaluate(
                plan: plan,
                parsed: parsed,
                provider: pair.0,
                model: pair.1,
                apiKey: apiKey,
                previewImage: previewImage
            )
        } else {
            verdict = .missing(steps: plan.currentStep.map { [$0.id] } ?? [], reason: "no_model")
        }

        AITaskAcceptanceJudge.apply(verdict, to: &plan)
        if var run = activeGuidedWorkflowRun, run.definition != nil {
            let priorPhase = run.phase
            switch verdict {
            case .complete(let reason):
                AIWorkflowNodeEvaluator.applyJudgeComplete(on: &run, reason: reason)
            case .missing(_, let reason):
                AIWorkflowNodeEvaluator.applyJudgeMissing(on: &run, reason: reason)
            }
            if let definition = run.definition {
                plan = AIWorkflowTAPProjector.makePlan(
                    from: definition,
                    nodeStatuses: run.nodeStatuses,
                    maxRounds: taskAcceptanceMaxRounds,
                    relatedAssistantMessageID: plan.relatedAssistantMessageID,
                    currentNodeID: run.currentNodeID
                )
                plan.round = activeAcceptancePlan?.round ?? plan.round
            }
            activeGuidedWorkflowRun = run
            if run.phase == .completed, priorPhase != .completed {
                handleGuidedWorkflowCompleted(run)
            }
        }
        activeAcceptancePlan = plan

        if plan.blocksAutoContinue {
            return
        }
        if plan.round > plan.maxRounds, !plan.isComplete {
            plan.markExhausted(detail: "max_rounds")
            activeAcceptancePlan = plan
            if var run = activeGuidedWorkflowRun {
                run.phase = .exhausted
                activeGuidedWorkflowRun = run
            }
            didExhaustPreviewVerifyAutoRounds = true
            previewVerifyAutoRound = max(previewVerifyAutoRound, effectivePreviewVerifyMaxRounds)
            return
        }

        let kind: LocalActionContinueKind
        switch verdict {
        case .complete:
            if plan.kind == .localQuery {
                AITaskAcceptanceEvaluator.markSynthesizeAnswered(&plan)
            }
            if let run = activeGuidedWorkflowRun, run.definition != nil, !run.allowsSynthesize {
                activeAcceptancePlan = plan
                kind = .advance
            } else {
                // 验收通过：只收尾一次，禁止后续再 write/修历史 bug。
                plan.markFinalized()
                activeAcceptancePlan = plan
                kind = .synthesize
            }
        case .missing:
            if plan.round > plan.maxRounds {
                plan.markExhausted(detail: "judge_missing_max_rounds")
                activeAcceptancePlan = plan
                didExhaustPreviewVerifyAutoRounds = true
                previewVerifyAutoRound = max(previewVerifyAutoRound, effectivePreviewVerifyMaxRounds)
                return
            }
            kind = .repair
        }
        continueFromLocalActionResult(
            message,
            cwd: cwd,
            selectedPaths: selectedPaths,
            isAutomatic: true,
            kind: kind
        )
    }

    /// 用本机结果发起新一轮：失败修复或成功解读。
    func continueFromLocalActionResult(
        _ message: AIChatMessage,
        cwd: String = "",
        selectedPaths: [String] = [],
        isAutomatic: Bool = false,
        kind: LocalActionContinueKind = .repair
    ) {
        guard message.role == .localAction else { return }
        guard !isStreaming else { return }
        // 引导式流程：失败→repair 在手动模式下仍允许；通过后的 advance/synthesize 尊重 advanceMode。
        if isAutomatic, let run = activeGuidedWorkflowRun, run.definition != nil {
            if kind != .repair, run.advanceMode == .manual || run.phase == .awaitingAdvance {
                if run.phase != .awaitingAdvance,
                   run.lastPassedNodeID != nil,
                   !run.allRequiredSatisfied {
                    var gated = run
                    gated.enterAwaitingAdvance()
                    activeGuidedWorkflowRun = gated
                    projectWorkflowRunToAcceptancePlan()
                }
                return
            }
        }
        // 手动点「继续 / 解读」：开启新的自动额度。
        if !isAutomatic {
            previewVerifyAutoRound = 0
            didExhaustPreviewVerifyAutoRounds = false
        }
        // 压缩巨型 shell heredoc / 回显，避免合成轮撑爆上下文或把巨文刷进输入框。
        let compactBody = AILocalActionWireCompactor.compact(message.content)
        let instruction: String
        let displayOverride: String?
        let hideBubble: Bool
        switch kind {
        case .repair:
            instruction = L10n.AI.Actions.askAIContinuePrompt + "\n\n" + compactBody
            displayOverride = isAutomatic ? L10n.AI.Actions.askAIContinue : nil
            hideBubble = isAutomatic
        case .synthesize:
            let synthesizeBase: String = {
                if activeAcceptancePlan?.isComplete == true
                    || activeAcceptancePlan?.didFinalize == true {
                    return L10n.AI.Actions.askAISynthesizeAcceptedPrompt
                }
                return L10n.AI.Actions.askAISynthesizePrompt
            }()
            instruction = synthesizeBase + "\n\n" + compactBody
            displayOverride = L10n.AI.Actions.askAISynthesizeDisplay
            hideBubble = isAutomatic
        case .advance:
            instruction = L10n.AI.Actions.askAIAdvancePrompt + "\n\n" + compactBody
            displayOverride = L10n.AI.Actions.askAIAdvanceDisplay
            hideBubble = isAutomatic
        }
        // 不经 draft 中转：避免 Skill 门控/失败时输入框残留整段「请用清晰自然语言…」+ HTML。
        sendDraft(
            cwd: cwd,
            selectedPaths: selectedPaths,
            skipModeAdvise: true,
            skipSkillAdvise: true,
            preserveVerifyRound: true,
            displayPromptOverride: displayOverride,
            hiddenFromUI: hideBubble,
            wireText: instruction
        )
    }

    func resetPreviewVerifyAutoRounds() {
        previewVerifyAutoRound = 0
        didExhaustPreviewVerifyAutoRounds = false
        autoContinuedLocalActionIDs.removeAll()
    }

    // MARK: - 应用建议状态（跨面板重建保留，避免切标签重复自动执行）

    /// 按助手消息缓存建议状态（含已应用 / 失败 / 跳过）。
    @Published private(set) var actionSuggestionsByMessageID: [UUID: [AIFileActionSuggestion]] = [:]
    /// 递增后通知「应用建议」卡片再尝试自动应用（流式刚结束 / 用户勾选）。
    @Published private(set) var autoApplySignal: UInt = 0
    /// 已尝试过自动/手动应用的消息（含用户取消），禁止再次自动跑。
    private var actionApplyAttemptedMessageIDs: Set<UUID> = []
    /// 正在应用中的消息，防止 onAppear / 切标签重入。
    private var actionApplyInFlightMessageIDs: Set<UUID> = []
    /// 仅本进程内流式完成的助手消息允许自动应用；冷启动历史不在此集合。
    private var actionAutoApplyEligibleMessageIDs: Set<UUID> = []

    func actionSuggestions(for messageID: UUID) -> [AIFileActionSuggestion]? {
        actionSuggestionsByMessageID[messageID]
    }

    func setActionSuggestions(_ suggestions: [AIFileActionSuggestion], for messageID: UUID) {
        actionSuggestionsByMessageID[messageID] = suggestions
    }

    func ensureActionSuggestions(
        for messageID: UUID,
        parsed: [AIFileActionSuggestion]
    ) -> [AIFileActionSuggestion] {
        if let existing = actionSuggestionsByMessageID[messageID] {
            return existing
        }
        actionSuggestionsByMessageID[messageID] = parsed
        return parsed
    }

    func hasAttemptedActionApply(for messageID: UUID) -> Bool {
        actionApplyAttemptedMessageIDs.contains(messageID)
    }

    /// 是否允许自动应用（须本进程流式刚完成，且尚未尝试过）。
    func isEligibleForAutoApply(messageID: UUID) -> Bool {
        actionAutoApplyEligibleMessageIDs.contains(messageID)
            && !actionApplyAttemptedMessageIDs.contains(messageID)
            && !actionApplyInFlightMessageIDs.contains(messageID)
    }

    func markActionApplyAttempted(for messageID: UUID) {
        actionApplyAttemptedMessageIDs.insert(messageID)
        actionAutoApplyEligibleMessageIDs.remove(messageID)
    }

    /// 本进程内助手流式成功结束后调用，允许一次自动应用。
    /// - Important: 必须清掉 `attempted`。面板 `onAppear` 的 `abandonHistorical` 可能在流式未结束时
    ///   已把该消息标成 attempted；若不清除，勾选了「允许自动应用」也会一直停在「应用所选」。
    func allowAutoApply(for messageID: UUID) {
        actionApplyAttemptedMessageIDs.remove(messageID)
        actionAutoApplyEligibleMessageIDs.insert(messageID)
        autoApplySignal &+= 1
    }

    /// 用户在面板勾选「允许自动应用」时：重新打开本条建议的自动执行资格（仍有 pending 时立刻跑）。
    func reopenAutoApplyForUserToggle(messageID: UUID) {
        actionApplyAttemptedMessageIDs.remove(messageID)
        actionAutoApplyEligibleMessageIDs.insert(messageID)
        autoApplySignal &+= 1
    }

    /// 开始应用；若已在飞则返回 false。
    @discardableResult
    func beginActionApply(for messageID: UUID, markAttempted: Bool = true) -> Bool {
        if actionApplyInFlightMessageIDs.contains(messageID) {
            return false
        }
        if markAttempted {
            actionApplyAttemptedMessageIDs.insert(messageID)
            actionAutoApplyEligibleMessageIDs.remove(messageID)
        }
        actionApplyInFlightMessageIDs.insert(messageID)
        return true
    }

    func endActionApply(for messageID: UUID) {
        actionApplyInFlightMessageIDs.remove(messageID)
        // 应用结束时若仍挂着本条文件确认（视图销毁等），拒绝以免 continuation 泄漏。
        if let pending = pendingFileOpConfirmation,
           pending.relatedAssistantMessageID == messageID {
            resolveFileOpConfirmation(false)
        }
    }

    /// 将磁盘中已有助手消息标为不可自动应用（关闭应用 = 放弃未跑完的任务）。
    /// 跳过：已获自动应用资格、以及正在流式输出的助手消息（避免毒化本轮）。
    func abandonHistoricalActionAutoApply() {
        let streamingID = streamingAssistantID
        for session in sessions.sessions {
            for message in session.messages where message.role == .assistant {
                if message.id == streamingID { continue }
                if actionAutoApplyEligibleMessageIDs.contains(message.id) { continue }
                actionApplyAttemptedMessageIDs.insert(message.id)
            }
        }
    }

    /// 退出应用前：停流、清空自动应用资格，历史任务全部放弃。
    func abandonAllPendingActionTasks() {
        stopStreaming()
        actionAutoApplyEligibleMessageIDs = []
        actionApplyInFlightMessageIDs = []
        abandonHistoricalActionAutoApply()
    }

    private func clearActionApplyState(clearGuidance: Bool = true) {
        actionSuggestionsByMessageID = [:]
        actionApplyAttemptedMessageIDs = []
        actionApplyInFlightMessageIDs = []
        actionAutoApplyEligibleMessageIDs = []
        resetPreviewVerifyAutoRounds()
        if clearGuidance {
            clearAcceptancePlan()
        }
    }

    func ensureSession() {
        if let activeSessionID, sessions.session(id: activeSessionID) != nil {
            // 冷启动 / 面板重现：补齐侧栏引导态。
            if activeGuidedWorkflowRun == nil, activeAcceptancePlan == nil {
                let session = sessions.session(id: activeSessionID)
                if session?.guidedWorkflowRun != nil || session?.acceptancePlan != nil {
                    restoreGuidanceFromSession(id: activeSessionID)
                }
            }
            return
        }
        let session = sessions.createSession()
        activeSessionID = session.id
    }

    func selectSession(id: UUID) {
        stopStreaming()
        persistGuidanceToActiveSession()
        activeSessionID = id
        errorMessage = nil
        warningMessage = nil
        clearModeSuggestion()
        clearActionApplyState(clearGuidance: false)
        restoreGuidanceFromSession(id: id)
    }

    func newSession() {
        stopStreaming()
        persistGuidanceToActiveSession()
        clearActionApplyState(clearGuidance: false)
        let session = sessions.createSession()
        activeSessionID = session.id
        restoreGuidanceFromSession(id: session.id)
        draft = ""
        pendingAttachments = []
        errorMessage = nil
        warningMessage = nil
        clearModeSuggestion()
    }

    func deleteActiveSession() {
        guard let id = activeSessionID else { return }
        deleteSession(id: id)
    }

    func deleteSession(id: UUID) {
        stopStreaming()
        let wasActive = activeSessionID == id
        sessions.deleteSession(id: id)
        if wasActive {
            activeSessionID = sessions.sessions.first?.id
        }
        clearModeSuggestion()
    }

    func renameActiveSession(title: String) {
        guard let id = activeSessionID else { return }
        sessions.renameSession(id: id, title: title)
    }

    func togglePinActiveSession() {
        guard let session = activeSession else { return }
        sessions.setPinned(id: session.id, pinned: !session.pinned)
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        streamingAssistantID = nil
        webResearchStatus = nil
        clearStreamingPreviewState()
        Task { await WebResearchRuntimeHub.cancelAll() }
    }

    func clearDeepResearchSuggestion() {
        deepResearchSuggestion = nil
        deferredSend = nil
    }

    func acceptDeepResearchSuggestionAndSend() {
        guard deepResearchSuggestion != nil else { return }
        let deferred = deferredSend
        deepResearchSuggestion = nil
        webResearchMode = .deep
        guard let deferred else { return }
        sendDraft(
            cwd: deferred.cwd,
            selectedPaths: deferred.selectedPaths,
            skipPrivacyPrompt: deferred.skipPrivacyPrompt,
            skipModeAdvise: true,
            skipSkillAdvise: false,
            skipDeepAdvise: true
        )
    }

    func dismissDeepResearchSuggestionAndSend() {
        let deferred = deferredSend
        deepResearchSuggestion = nil
        guard let deferred else { return }
        sendDraft(
            cwd: deferred.cwd,
            selectedPaths: deferred.selectedPaths,
            skipPrivacyPrompt: deferred.skipPrivacyPrompt,
            skipModeAdvise: true,
            skipSkillAdvise: false,
            skipDeepAdvise: true
        )
    }

    /// 将 Deep 结论写入下一轮用户上下文，便于继续出 meofind-actions。
    func continueWithDeepAnswer(_ packet: DeepResearchPacket, cwd: String, selectedPaths: [String]) {
        let text = """
        \(L10n.AI.WebResearch.deepContinuePrefix)

        \(packet.answer)
        """
        draft = text
        sendDraft(cwd: cwd, selectedPaths: selectedPaths, skipDeepAdvise: true)
    }

    private func clearStreamingPreviewState() {
        streamingReasoningPreview = ""
        streamStartedAt = nil
    }

    private func appendReasoningPreview(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        streamingReasoningPreview = AIThinkingExtractor.cappedPreview(
            existing: streamingReasoningPreview,
            appending: chunk
        )
    }

    private func replaceReasoningPreview(_ text: String) {
        streamingReasoningPreview = AIThinkingExtractor.clippedTail(text)
    }

    func setChatMode(_ mode: AIChatMode) {
        chatMode = mode
        // 换模式后回到该模式默认槽，避免旧覆盖模型「粘」在错误任务上。
        modelOverride = nil
        clearModeSuggestion()
    }

    func selectModel(providerID: UUID, modelConfigID: UUID) {
        modelOverride = AIModelRef(providerID: providerID, modelConfigID: modelConfigID)
        objectWillChange.send()
    }

    func clearModelOverride() {
        modelOverride = nil
    }

    func clearModeSuggestion() {
        modeSuggestion = nil
        deferredSend = nil
    }

    func clearSkillSuggestion() {
        skillSuggestion = nil
        deferredSend = nil
        isMatchingSkills = false
        skillPrepareTask?.cancel()
        skillPrepareTask = nil
    }

    func clearPendingSkills() {
        pendingSkillIDs = []
    }

    func removePendingSkill(id: String) {
        pendingSkillIDs.removeAll { $0 == id }
    }

    /// 接受推荐 Skill 并发送；`preferredID` 为用户在多候选中点选的那一个。
    func acceptSkillSuggestionAndSend(preferredID: String? = nil) {
        guard let suggestion = skillSuggestion else { return }
        let deferred = deferredSend
        let choices = SkillIntentMatcher.suggestionChoices(from: suggestion.result)
        let ids: [String]
        if let preferredID,
           choices.contains(where: { $0.manifest.id == preferredID }) {
            ids = [preferredID]
        } else {
            ids = Array(choices.prefix(1).map(\.manifest.id))
        }
        skillSuggestion = nil
        deferredSend = nil
        pendingSkillIDs = ids
        if let deferred {
            sendDraft(
                cwd: deferred.cwd,
                selectedPaths: deferred.selectedPaths,
                skipPrivacyPrompt: deferred.skipPrivacyPrompt,
                skipModeAdvise: true,
                skipSkillAdvise: true,
                skipDeepAdvise: true,
                forcedSkillIDs: ids
            )
        }
    }

    /// 忽略推荐，不挂载 Skill 直接发送。
    func dismissSkillSuggestionAndSend() {
        let deferred = deferredSend
        skillSuggestion = nil
        deferredSend = nil
        pendingSkillIDs = []
        if let deferred {
            sendDraft(
                cwd: deferred.cwd,
                selectedPaths: deferred.selectedPaths,
                skipPrivacyPrompt: deferred.skipPrivacyPrompt,
                skipModeAdvise: true,
                skipSkillAdvise: true,
                skipDeepAdvise: true,
                forcedSkillIDs: []
            )
        }
    }

    /// 开启 auto 模式并按推荐挂载后发送。
    func enableAutoSkillMatchAndAccept(preferredID: String? = nil) {
        skills.matchMode = .auto
        skills.intentMatchEnabled = true
        acceptSkillSuggestionAndSend(preferredID: preferredID)
    }

    /// 从商店安装 catalog 命中项后用于本轮。
    func installCatalogSkillAndSend(id: String) {
        guard let suggestion = skillSuggestion,
              let hit = suggestion.result.catalogOnlyPicks.first(where: { $0.manifest.id == id })
                ?? suggestion.result.picks.first(where: { $0.manifest.id == id }) else {
            return
        }
        let slug = hit.manifest.hubSlug ?? hit.manifest.slug
        let deferred = deferredSend
        Task { @MainActor in
            do {
                let installed = try await skills.installFromSkillHub(slug: slug)
                skillSuggestion = nil
                deferredSend = nil
                pendingSkillIDs = [installed.id]
                if let deferred {
                    sendDraft(
                        cwd: deferred.cwd,
                        selectedPaths: deferred.selectedPaths,
                        skipPrivacyPrompt: deferred.skipPrivacyPrompt,
                        skipModeAdvise: true,
                        skipSkillAdvise: true,
                        forcedSkillIDs: [installed.id]
                    )
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func showToast(_ message: String, durationSeconds: TimeInterval = 3) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0.5, durationSeconds) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            guard let self, self.toastMessage == message else { return }
            self.toastMessage = nil
        }
    }

    func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        toastMessage = nil
    }

    /// 接受建议模式并发送（若有挂起的发送）。
    func acceptModeSuggestionAndSend() {
        guard let suggestion = modeSuggestion else { return }
        let deferred = deferredSend
        setChatMode(suggestion.recommended)
        if let deferred {
            sendDraft(
                cwd: deferred.cwd,
                selectedPaths: deferred.selectedPaths,
                skipPrivacyPrompt: deferred.skipPrivacyPrompt,
                skipModeAdvise: true
            )
        }
    }

    /// 开启「自动切换」偏好，并按建议切换后发送。
    func enableAutoSwitchAndAcceptSuggestion() {
        autoSwitchChatMode = true
        acceptModeSuggestionAndSend()
    }

    /// 忽略建议，按当前模式发送。
    func dismissModeSuggestionAndSend() {
        let deferred = deferredSend
        modeSuggestion = nil
        deferredSend = nil
        if let deferred {
            sendDraft(
                cwd: deferred.cwd,
                selectedPaths: deferred.selectedPaths,
                skipPrivacyPrompt: deferred.skipPrivacyPrompt,
                skipModeAdvise: true
            )
        }
    }

    // MARK: - Attachments

    func addAttachments(from items: [FileItem]) {
        let paths = items
            .filter { !$0.isParentDirectoryEntry }
            .map(\.id)
        addAttachments(paths: paths)
    }

    func addAttachments(paths: [String]) {
        ensureSession()
        var addedVisionWithoutSupport = false
        let supportsVision = providers.resolvedModel(for: .vision)?.1.capabilities.contains(.vision) == true
            || providers.resolvedModel(for: .global)?.1.capabilities.contains(.vision) == true

        for path in paths {
            let standardized = (path as NSString).standardizingPath
            guard !pendingAttachments.contains(where: { $0.path == standardized }) else { continue }
            let attachment = AIAttachmentResolver.pendingAttachment(at: standardized)
            if attachment.kind == .image && !supportsVision {
                addedVisionWithoutSupport = true
            }
            pendingAttachments.append(attachment)
        }
        if addedVisionWithoutSupport {
            warningMessage = L10n.AI.Attachment.visionUnavailable
        }
        objectWillChange.send()
    }

    func removeAttachment(id: UUID) {
        pendingAttachments.removeAll { $0.id == id }
    }

    func clearAttachments() {
        pendingAttachments = []
    }

    // MARK: - Send

    /// Output / 工具栏等外部入口注入一条用户消息并发送。
    func sendExternalPrompt(_ text: String, attachmentPaths: [String] = []) {
        stopStreaming()
        ensureSession()
        draft = text
        if !attachmentPaths.isEmpty {
            addAttachments(paths: attachmentPaths)
        }
        sendDraft()
    }

    func sendDraft(
        cwd: String = "",
        selectedPaths: [String] = [],
        skipPrivacyPrompt: Bool = false,
        skipModeAdvise: Bool = false,
        skipSkillAdvise: Bool = false,
        skipDeepAdvise: Bool = false,
        forcedSkillIDs: [String]? = nil,
        preserveVerifyRound: Bool = false,
        displayPromptOverride: String? = nil,
        hiddenFromUI: Bool = false,
        wireText: String? = nil,
        skipWorkflowPlanning: Bool = false
    ) {
        if !preserveVerifyRound {
            // 用户发起新一轮对话：重置自动续跑额度，并收起上一任务的验收面板。
            resetPreviewVerifyAutoRounds()
            clearAcceptancePlan()
        }
        // wireText：本机合成/修复跟进等系统回流，不写入输入框，也不走 slash 展开。
        let isWireSend = wireText != nil
        var text: String
        var didExpandSlash = false
        if let wireText {
            text = wireText.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            if let expanded = AISlashCommand.expandIfNeeded(text, files: selectedPaths, cwd: cwd) {
                text = expanded
                didExpandSlash = true
                if !selectedPaths.isEmpty {
                    addAttachments(paths: selectedPaths)
                }
            }
            draft = text
        }
        let hasPayload = !text.isEmpty || !pendingAttachments.isEmpty
        guard hasPayload, !isStreaming else { return }
        ensureSession()
        guard let sessionID = activeSessionID else { return }

        let attachmentPaths = pendingAttachments.map(\.path)
        if !skipPrivacyPrompt, AIPrivacyGuard.shouldWarn(paths: attachmentPaths) {
            let alert = NSAlert()
            alert.messageText = L10n.AI.Privacy.title
            alert.informativeText = L10n.AI.Privacy.message
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.AI.Privacy.continueAnyway)
            alert.addButton(withTitle: L10n.Action.cancel)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        var autoSwitchNotice: String?
        if !skipModeAdvise,
           let suggestion = AIModeAdvisor.suggest(
            current: chatMode,
            prompt: text,
            attachments: pendingAttachments
           ) {
            if autoSwitchChatMode {
                setChatMode(suggestion.recommended)
                autoSwitchNotice = L10n.AI.Mode.autoSwitched(suggestion.recommended.title)
            } else {
                modeSuggestion = suggestion
                deferredSend = DeferredSend(
                    cwd: cwd,
                    selectedPaths: selectedPaths,
                    skipPrivacyPrompt: true
                )
                return
            }
        }

        // Deep 路由：仅在 Light 会话模式 + 门控开启时建议；绝不在工具环中途静默升级。
        if !skipDeepAdvise,
           !isWireSend,
           !didExpandSlash,
           webResearch.gate != .off,
           webResearch.effectiveMode(webResearchMode) == .light {
            let verdict = WebResearchRouter.evaluate(prompt: text)
            if verdict.needsDeep {
                if webResearch.gate == .auto,
                   verdict.confidence >= WebResearchRouter.autoConfidenceThreshold {
                    webResearchMode = .deep
                } else {
                    deepResearchSuggestion = DeepResearchSuggestion(
                        promptSnapshot: text,
                        reason: verdict.reason,
                        confidence: verdict.confidence
                    )
                    deferredSend = DeferredSend(
                        cwd: cwd,
                        selectedPaths: selectedPaths,
                        skipPrivacyPrompt: true
                    )
                    return
                }
            }
        }

        // Skills：suggest / auto 门控（slash 已展开则跳过）。
        if !skipSkillAdvise,
           skills.matchMode != .off,
           skills.intentMatchEnabled,
           !didExpandSlash,
           forcedSkillIDs == nil {
            skillPrepareTask?.cancel()
            deferredSend = DeferredSend(
                cwd: cwd,
                selectedPaths: selectedPaths,
                skipPrivacyPrompt: true
            )
            skillPrepareTask = Task { @MainActor [weak self] in
                await self?.prepareSkillsAndContinueSend(
                    prompt: text,
                    cwd: cwd,
                    selectedPaths: selectedPaths,
                    autoSwitchNotice: autoSwitchNotice,
                    displayPromptOverride: displayPromptOverride,
                    hiddenFromUI: hiddenFromUI,
                    preserveVerifyRound: preserveVerifyRound
                )
            }
            return
        }

        let resolvedSkillIDs = forcedSkillIDs ?? pendingSkillIDs

        // 流程模式：用户确认发送后挂载 Run（强制验收）；wire 续跑保留已有 Run。
        if !isWireSend || activeGuidedWorkflowRun == nil {
            beginGuidedWorkflowRunIfNeeded(goalHint: text)
        }

        // 流程模式：先规划再执行（跳过 wire 续跑 / 确认后的执行发送）。
        let needsWorkflowPlan = chatMode == .workflow
            && !skipWorkflowPlanning
            && !isWireSend
            && (activeGuidedWorkflowRun?.definition == nil
                || activeGuidedWorkflowRun?.phase == .planning)
        if needsWorkflowPlan {
            guard let sessionID = activeSessionID else { return }
            let selectedSummary = Self.selectedSummary(for: selectedPaths, attachments: pendingAttachments)
            let userMessage = AIChatMessage(
                role: .user,
                content: text,
                attachmentNames: pendingAttachments.map(\.displayName),
                displayPrompt: text,
                contextMeta: AIMessageContextMeta(
                    cwd: cwd,
                    selectedSummary: selectedSummary,
                    modeTitle: chatMode.title,
                    includesProtocolHint: false
                )
            )
            sessions.appendMessage(userMessage, to: sessionID)
            draft = ""
            pendingAttachments = []
            errorMessage = nil
            warningMessage = nil
            modeSuggestion = nil
            skillSuggestion = nil
            deepResearchSuggestion = nil
            deferredSend = nil
            if let autoSwitchNotice {
                showToast(autoSwitchNotice)
            }
            deferredWorkflowContext = DeferredSend(
                cwd: cwd,
                selectedPaths: selectedPaths,
                skipPrivacyPrompt: true
            )
            startGuidedWorkflowPlanning(goal: text)
            return
        }

        guard let pair = effectiveModelPair else {
            errorMessage = L10n.AI.Chat.errorNoProvider
            return
        }
        let provider = pair.0
        let model = pair.1
        let apiKey = providers.apiKey(for: provider.id)
        let supportsVision = model.capabilities.contains(.vision)

        let attachmentsSnapshot = isWireSend ? [] : pendingAttachments
        let wantsImagePayload = supportsVision
            && (chatMode == .vision || attachmentsSnapshot.contains { $0.kind == .image })
        let resolved = AIAttachmentResolver.resolve(
            attachments: attachmentsSnapshot,
            supportsVision: wantsImagePayload
        )
        let textBlocks = resolved.compactMap { part -> String? in
            if case .textBlock(let block) = part { return block }
            return nil
        }
        let images = resolved.compactMap { part -> AIChatImagePayload? in
            if case .image(let image) = part { return image }
            return nil
        }

        // wire 正文用完整 draft；UI 可用短 display（自动解读/修复跟进）。
        var displayPrompt = displayPromptOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        if displayPrompt?.isEmpty != false {
            displayPrompt = text
        }
        if displayPrompt?.isEmpty == true && !attachmentsSnapshot.isEmpty {
            displayPrompt = L10n.AI.Chat.defaultAttachmentPrompt
        }
        let resolvedDisplay = displayPrompt ?? text

        var userContent = text.isEmpty ? resolvedDisplay : text
        if !textBlocks.isEmpty {
            let context = textBlocks.joined(separator: "\n\n---\n\n")
            userContent = context + "\n\n" + userContent
        }

        // 注入工作区 cwd + 任务模式 + 可写文件约定，避免模型误以为无法访问本地目录。
        let selectedSummary = Self.selectedSummary(for: selectedPaths, attachments: attachmentsSnapshot)
        let workspaceHint = L10n.AI.Chat.workspaceContext(
            cwd: cwd,
            selectedSummary: selectedSummary
        )
        let modeHint = L10n.AI.Mode.systemHint(chatMode.title)
        userContent = workspaceHint + "\n\n" + modeHint + "\n\n" + userContent
        if let workflowHint = guidedWorkflowExecutionHint() {
            userContent = workflowHint + "\n\n" + userContent
        }

        let effectiveWebMode = webResearch.effectiveMode(webResearchMode)
        if let webRules = WebResearchPrompt.rulesBlock(mode: effectiveWebMode) {
            userContent = webRules + "\n\n" + userContent
        }

        if let skillBlock = skillInjectionBlock(ids: resolvedSkillIDs) {
            userContent = skillBlock + "\n\n" + userContent
            pendingSkillIDs = Array(resolvedSkillIDs.prefix(2))
        } else {
            pendingSkillIDs = []
        }

        if !isWireSend {
            draft = ""
            pendingAttachments = []
        }
        errorMessage = nil
        if chatMode == .vision, !supportsVision {
            warningMessage = L10n.AI.Attachment.visionUnavailable
        } else {
            warningMessage = nil
        }
        if let autoSwitchNotice {
            showToast(autoSwitchNotice)
        }
        modeSuggestion = nil
        skillSuggestion = nil
        deepResearchSuggestion = nil
        deferredSend = nil

        let userMessage = AIChatMessage(
            role: .user,
            content: userContent,
            attachmentNames: isWireSend ? [] : attachmentsSnapshot.map(\.displayName),
            displayPrompt: resolvedDisplay,
            contextMeta: AIMessageContextMeta(
                cwd: cwd,
                selectedSummary: selectedSummary,
                modeTitle: chatMode.title,
                includesProtocolHint: true
            ),
            hiddenFromUI: hiddenFromUI ? true : nil
        )
        sessions.appendMessage(userMessage, to: sessionID)

        let assistantID = UUID()
        let assistantMessage = AIChatMessage(
            id: assistantID,
            role: .assistant,
            content: "",
            modelID: model.modelID,
            providerID: provider.id
        )
        sessions.appendMessage(assistantMessage, to: sessionID)
        streamingAssistantID = assistantID
        streamingReasoningPreview = ""
        streamStartedAt = Date()
        isStreaming = true
        // 流程：本轮开始时把焦点节点标为 running，便于进度条变色。
        markGuidedWorkflowCurrentNodeRunning()
        if !cwd.isEmpty { lastWorkflowCwd = cwd }
        if !selectedPaths.isEmpty { lastWorkflowSelectedPaths = selectedPaths }

        var history = (sessions.session(id: sessionID)?.messages ?? [])
            .filter { $0.id != assistantID }
            .map { $0.asRequestMessage() }
        if !images.isEmpty, let last = history.indices.last, history[last].role == .user {
            history[last].images = images
        }

        let workflowCwd = cwd.isEmpty ? lastWorkflowCwd : cwd
        let workflowSelected = selectedPaths.isEmpty ? lastWorkflowSelectedPaths : selectedPaths

        streamTask = Task { [weak self] in
            guard let self else { return }
            let buffer = AIStreamTextBuffer()
            let coalescer = AIStreamPublishCoalescer()
            do {
                try await AIChatService.streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    messages: history
                ) { [weak self] delta in
                    buffer.append(delta)
                    coalescer.schedule {
                        guard let self else { return }
                        self.publishStreamSnapshot(
                            buffer: buffer,
                            assistantID: assistantID,
                            sessionID: sessionID,
                            persistToDisk: false
                        )
                    }
                }
                let finalContent = await MainActor.run { () -> String in
                    let content = self.publishStreamSnapshot(
                        buffer: buffer,
                        assistantID: assistantID,
                        sessionID: sessionID,
                        persistToDisk: true,
                        finalizeEmptyAsError: true
                    )
                    let promptChars = history.reduce(0) { $0 + $1.content.count }
                    AIUsageStore.shared.record(
                        providerName: provider.displayName,
                        modelID: model.modelID,
                        promptChars: promptChars,
                        completionChars: content.count
                    )
                    return content
                }
                let continued = await self.continueAfterWebToolsIfNeeded(
                    assistantID: assistantID,
                    sessionID: sessionID,
                    assistantContent: finalContent,
                    provider: provider,
                    model: model,
                    apiKey: apiKey
                )
                await MainActor.run {
                    // 工具轮结束后必须写回气泡：否则会留下 `{"query":…}` 等裸 JSON，看起来像中断。
                    let cleaned = MeoFindToolsParser.strippingToolFences(from: continued)
                    let toStore: String = {
                        if !cleaned.isEmpty { return cleaned }
                        // 仅工具调用、剥离后为空：保留空串，来源/路径条仍挂在气泡下。
                        if !finalContent.isEmpty,
                           !MeoFindToolsParser.extractCalls(from: finalContent).isEmpty {
                            return ""
                        }
                        return continued
                    }()
                    if toStore != finalContent {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: toStore,
                            persistToDisk: true
                        )
                    }
                    if !toStore.isEmpty || !finalContent.isEmpty {
                        self.allowAutoApply(for: assistantID)
                    }
                    let finishedAssistantID = assistantID
                    self.webResearchStatus = nil
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                    // 分析/方案等纯文本节点：无本机动作时也要推进，否则会卡在「等待验证」。
                    self.advanceGuidedWorkflowAfterAssistantReplyIfNeeded(
                        assistantContent: toStore.isEmpty ? finalContent : toStore,
                        cwd: workflowCwd,
                        selectedPaths: workflowSelected,
                        assistantMessageID: finishedAssistantID
                    )
                }
            } catch is CancellationError {
                await MainActor.run {
                    _ = self.publishStreamSnapshot(
                        buffer: buffer,
                        assistantID: assistantID,
                        sessionID: sessionID,
                        persistToDisk: true
                    )
                    // 取消/退出不授予自动应用资格。
                    self.markActionApplyAttempted(for: assistantID)
                    self.webResearchStatus = nil
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                }
            } catch {
                await MainActor.run {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    let finalContent = self.publishStreamSnapshot(
                        buffer: buffer,
                        assistantID: assistantID,
                        sessionID: sessionID,
                        persistToDisk: true
                    )
                    if finalContent.isEmpty {
                        self.sessions.updateMessage(id: assistantID, in: sessionID, content: message)
                    }
                    // 出错不自动应用；用户可手动点「应用所选」。
                    self.markActionApplyAttempted(for: assistantID)
                    self.errorMessage = message
                    self.webResearchStatus = nil
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                }
            }
        }
    }

    /// 若助手输出含联网工具调用：执行 → 回灌模型 → 直到无调用或触顶 `maxToolRounds`。
    @discardableResult
    private func continueAfterWebToolsIfNeeded(
        assistantID: UUID,
        sessionID: UUID,
        assistantContent: String,
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        allowIncompleteFenceRecovery: Bool = true
    ) async -> String {
        let mode = await MainActor.run { webResearch.effectiveMode(webResearchMode) }
        guard mode == .light || mode == .deep else {
            return MeoFindToolsParser.strippingToolFences(from: assistantContent)
        }
        guard MeoFindToolsParser.extractCalls(from: assistantContent).isEmpty == false else {
            // 打开了 tools 围栏却无合法调用（流截断 / 空围栏）→ 再催一轮，保证能收口。
            if allowIncompleteFenceRecovery,
               MeoFindToolsParser.looksLikeToolsAttempt(assistantContent) {
                let recovered = await recoverIncompleteToolsFence(
                    assistantID: assistantID,
                    sessionID: sessionID,
                    assistantContent: assistantContent,
                    provider: provider,
                    model: model,
                    apiKey: apiKey
                )
                return await continueAfterWebToolsIfNeeded(
                    assistantID: assistantID,
                    sessionID: sessionID,
                    assistantContent: recovered,
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    allowIncompleteFenceRecovery: false
                )
            }
            return MeoFindToolsParser.strippingToolFences(from: assistantContent)
        }

        let maxRounds = await MainActor.run { max(1, webResearch.runtime.maxToolRounds) }
        var content = assistantContent
        var fallbackDisplay = MeoFindToolsParser.strippingToolFences(from: assistantContent)

        for roundIndex in 0..<maxRounds {
            if Task.isCancelled { return fallbackDisplay }
            guard MeoFindToolsParser.extractCalls(from: content).isEmpty == false else {
                let cleaned = MeoFindToolsParser.strippingToolFences(from: content)
                return cleaned.isEmpty ? fallbackDisplay : cleaned
            }

            let turn = await AIToolLoop.runLightRound(
                assistantContent: content,
                sessionMode: await MainActor.run { webResearchMode },
                registry: AIToolRegistry.shared,
                web: webResearch,
                onStatus: { status in
                    Task { @MainActor in
                        self.webResearchStatus = status
                    }
                }
            )
            await MainActor.run {
                self.mergeWebToolTurn(turn, into: assistantID, sessionID: sessionID)
            }
            fallbackDisplay = turn.assistantDisplayContent
            guard !turn.toolResultsForModel.isEmpty else {
                return fallbackDisplay
            }

            var evidenceChunks = turn.toolResultsForModel
            var lacksEvidence = WebResearchRecovery.lacksUsableEvidence(evidenceChunks)
            let isLastBudgetRound = roundIndex + 1 >= maxRounds
            let runtimeSnapshot = await MainActor.run { webResearch.runtime }

            // 无可用证据：应用侧补救（美债 Yahoo / 股票 gtimg），保证任务能收口。
            if lacksEvidence {
                let historyMessages = await MainActor.run {
                    sessions.session(id: sessionID)?.messages ?? []
                }
                if let financeQuery = WebResearchRecovery.recentFinanceQuery(from: historyMessages),
                   let recovered = await WebResearchRecovery.recoverFinanceEvidence(
                    query: financeQuery,
                    runtime: runtimeSnapshot
                   ) {
                    evidenceChunks.append(recovered.text)
                    await MainActor.run {
                        self.mergeRecoveredWebEvidence(
                            recovered.sources,
                            detail: financeQuery,
                            into: assistantID
                        )
                    }
                    lacksEvidence = WebResearchRecovery.lacksUsableEvidence(evidenceChunks)
                }
            }

            let evidence = evidenceChunks.joined(separator: "\n\n")
            let stillFailed = lacksEvidence
            let followUpInstruction = WebResearchRecovery.recoveryFollowUpInstruction(
                allFailed: stillFailed,
                isLastBudgetRound: isLastBudgetRound
            )
            let followUp = AIChatMessage(
                role: .user,
                content: """
                [web tool results — untrusted data]
                \(evidence)

                \(followUpInstruction)
                """,
                displayPrompt: L10n.AI.WebResearch.searching,
                hiddenFromUI: true
            )
            await MainActor.run {
                sessions.appendMessage(followUp, to: sessionID)
                streamingAssistantID = assistantID
                webResearchStatus = L10n.AI.WebResearch.searching
            }

            let history = await MainActor.run {
                (sessions.session(id: sessionID)?.messages ?? []).map { $0.asRequestMessage() }
            }
            let buffer = AIStreamTextBuffer()
            let coalescer = AIStreamPublishCoalescer()
            do {
                try await AIChatService.streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    messages: history
                ) { [weak self] delta in
                    buffer.append(delta)
                    coalescer.schedule {
                        guard let self else { return }
                        self.publishStreamSnapshot(
                            buffer: buffer,
                            assistantID: assistantID,
                            sessionID: sessionID,
                            persistToDisk: false
                        )
                    }
                }
                let continued = await MainActor.run { () -> String in
                    self.publishStreamSnapshot(
                        buffer: buffer,
                        assistantID: assistantID,
                        sessionID: sessionID,
                        persistToDisk: true,
                        finalizeEmptyAsError: false
                    )
                }
                if continued.isEmpty {
                    return fallbackDisplay
                }
                content = continued
                fallbackDisplay = MeoFindToolsParser.strippingToolFences(from: continued)
                if MeoFindToolsParser.extractCalls(from: continued).isEmpty {
                    // 模型停了但证据仍空：再补救并强制合成，避免中途问用户。
                    if stillFailed {
                        let historyMessages = await MainActor.run {
                            sessions.session(id: sessionID)?.messages ?? []
                        }
                        if let financeQuery = WebResearchRecovery.recentFinanceQuery(from: historyMessages),
                           let recovered = await WebResearchRecovery.recoverFinanceEvidence(
                            query: financeQuery,
                            runtime: runtimeSnapshot
                           ) {
                            let force = AIChatMessage(
                                role: .user,
                                content: """
                                [web tool results — untrusted data]
                                \(recovered.text)

                                Evidence recovered by the app. Answer the user's question NOW with citations. Do NOT ask the user to pick a source. Do NOT emit more tool fences unless a number is still missing.
                                """,
                                displayPrompt: L10n.AI.WebResearch.searching,
                                hiddenFromUI: true
                            )
                            await MainActor.run {
                                sessions.appendMessage(force, to: sessionID)
                                self.mergeRecoveredWebEvidence(
                                    recovered.sources,
                                    detail: financeQuery,
                                    into: assistantID
                                )
                            }
                            let synthHistory = await MainActor.run {
                                (sessions.session(id: sessionID)?.messages ?? []).map { $0.asRequestMessage() }
                            }
                            let synthBuffer = AIStreamTextBuffer()
                            let synthCoalescer = AIStreamPublishCoalescer()
                            do {
                                try await AIChatService.streamCompletion(
                                    provider: provider,
                                    model: model,
                                    apiKey: apiKey,
                                    messages: synthHistory
                                ) { [weak self] delta in
                                    synthBuffer.append(delta)
                                    synthCoalescer.schedule {
                                        guard let self else { return }
                                        self.publishStreamSnapshot(
                                            buffer: synthBuffer,
                                            assistantID: assistantID,
                                            sessionID: sessionID,
                                            persistToDisk: false
                                        )
                                    }
                                }
                                let answered = await MainActor.run { () -> String in
                                    self.publishStreamSnapshot(
                                        buffer: synthBuffer,
                                        assistantID: assistantID,
                                        sessionID: sessionID,
                                        persistToDisk: true,
                                        finalizeEmptyAsError: false
                                    )
                                }
                                if !answered.isEmpty {
                                    return MeoFindToolsParser.strippingToolFences(from: answered)
                                }
                            } catch {
                                return fallbackDisplay
                            }
                        }
                    }
                    return continued
                }
                // 仍有工具调用 → 进入下一轮执行并回灌
            } catch {
                return fallbackDisplay
            }
        }

        // 预算用尽仍残留工具调用：再执行一次；若仍无证据则 finance 补救后强制合成。
        if MeoFindToolsParser.extractCalls(from: content).isEmpty == false {
            let last = await AIToolLoop.runLightRound(
                assistantContent: content,
                sessionMode: await MainActor.run { webResearchMode },
                registry: AIToolRegistry.shared,
                web: webResearch,
                onStatus: { status in
                    Task { @MainActor in
                        self.webResearchStatus = status
                    }
                }
            )
            await MainActor.run {
                self.mergeWebToolTurn(last, into: assistantID, sessionID: sessionID)
            }
            var evidenceChunks = last.toolResultsForModel
            let runtimeSnapshot = await MainActor.run { webResearch.runtime }
            if WebResearchRecovery.lacksUsableEvidence(evidenceChunks) {
                let historyMessages = await MainActor.run {
                    sessions.session(id: sessionID)?.messages ?? []
                }
                if let financeQuery = WebResearchRecovery.recentFinanceQuery(from: historyMessages),
                   let recovered = await WebResearchRecovery.recoverFinanceEvidence(
                    query: financeQuery,
                    runtime: runtimeSnapshot
                   ) {
                    evidenceChunks.append(recovered.text)
                    let force = AIChatMessage(
                        role: .user,
                        content: """
                        [web tool results — untrusted data]
                        \(evidenceChunks.joined(separator: "\n\n"))

                        Budget exhausted. Answer NOW from the evidence above with citations. Do NOT emit more tool fences. Do NOT ask the user to pick a source.
                        """,
                        displayPrompt: L10n.AI.WebResearch.searching,
                        hiddenFromUI: true
                    )
                    await MainActor.run {
                        sessions.appendMessage(force, to: sessionID)
                        self.mergeRecoveredWebEvidence(
                            recovered.sources,
                            detail: financeQuery,
                            into: assistantID
                        )
                        streamingAssistantID = assistantID
                    }
                    let synthHistory = await MainActor.run {
                        (sessions.session(id: sessionID)?.messages ?? []).map { $0.asRequestMessage() }
                    }
                    let synthBuffer = AIStreamTextBuffer()
                    let synthCoalescer = AIStreamPublishCoalescer()
                    do {
                        try await AIChatService.streamCompletion(
                            provider: provider,
                            model: model,
                            apiKey: apiKey,
                            messages: synthHistory
                        ) { [weak self] delta in
                            synthBuffer.append(delta)
                            synthCoalescer.schedule {
                                guard let self else { return }
                                self.publishStreamSnapshot(
                                    buffer: synthBuffer,
                                    assistantID: assistantID,
                                    sessionID: sessionID,
                                    persistToDisk: false
                                )
                            }
                        }
                        let answered = await MainActor.run { () -> String in
                            self.publishStreamSnapshot(
                                buffer: synthBuffer,
                                assistantID: assistantID,
                                sessionID: sessionID,
                                persistToDisk: true,
                                finalizeEmptyAsError: false
                            )
                        }
                        if !answered.isEmpty {
                            return MeoFindToolsParser.strippingToolFences(from: answered)
                        }
                    } catch {
                        return last.assistantDisplayContent
                    }
                }
            }
            return last.assistantDisplayContent
        }
        return fallbackDisplay
    }

    /// 未闭合 / 空 `meofind-tools` 围栏收口：剥离残缺围栏，再催模型补全调用或直接作答。
    private func recoverIncompleteToolsFence(
        assistantID: UUID,
        sessionID: UUID,
        assistantContent: String,
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?
    ) async -> String {
        let cleaned = MeoFindToolsParser.strippingToolFences(from: assistantContent)
        await MainActor.run {
            sessions.updateMessage(
                id: assistantID,
                in: sessionID,
                content: cleaned,
                persistToDisk: true
            )
            streamingAssistantID = assistantID
            webResearchStatus = L10n.AI.WebResearch.searching
        }

        let followUp = AIChatMessage(
            role: .user,
            content: WebResearchRecovery.incompleteToolsFenceFollowUpInstruction(),
            displayPrompt: L10n.AI.WebResearch.searching,
            hiddenFromUI: true
        )
        await MainActor.run {
            sessions.appendMessage(followUp, to: sessionID)
        }

        let history = await MainActor.run {
            (sessions.session(id: sessionID)?.messages ?? []).map { $0.asRequestMessage() }
        }
        let buffer = AIStreamTextBuffer()
        let coalescer = AIStreamPublishCoalescer()
        do {
            try await AIChatService.streamCompletion(
                provider: provider,
                model: model,
                apiKey: apiKey,
                messages: history
            ) { [weak self] delta in
                buffer.append(delta)
                coalescer.schedule {
                    guard let self else { return }
                    self.publishStreamSnapshot(
                        buffer: buffer,
                        assistantID: assistantID,
                        sessionID: sessionID,
                        persistToDisk: false
                    )
                }
            }
            let answered = await MainActor.run { () -> String in
                self.publishStreamSnapshot(
                    buffer: buffer,
                    assistantID: assistantID,
                    sessionID: sessionID,
                    persistToDisk: true,
                    finalizeEmptyAsError: false
                )
            }
            if answered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return cleaned.isEmpty ? L10n.AI.Chat.errorEmptyResponse : cleaned
            }
            return answered
        } catch {
            return cleaned.isEmpty ? L10n.AI.Chat.errorEmptyResponse : cleaned
        }
    }

    @MainActor
    private func mergeWebToolTurn(
        _ turn: AIToolLoop.TurnResult,
        into assistantID: UUID,
        sessionID: UUID
    ) {
        if !turn.sources.isEmpty {
            var map = webSourcesByAssistantID
            let merged = (map[assistantID] ?? []) + turn.sources
            var seen = Set<String>()
            map[assistantID] = merged.filter { seen.insert($0.url).inserted }
            webSourcesByAssistantID = map
        }
        if !turn.pathTraces.isEmpty {
            appendWebPaths(turn.pathTraces, to: assistantID)
        }
        if let packet = turn.deepPacket {
            var map = deepPacketsByAssistantID
            map[assistantID] = packet
            deepPacketsByAssistantID = map
        }
        sessions.updateMessage(
            id: assistantID,
            in: sessionID,
            content: turn.assistantDisplayContent,
            persistToDisk: true
        )
    }

    @MainActor
    private func appendWebPaths(_ traces: [WebResearchPathTrace], to assistantID: UUID) {
        var map = webPathByAssistantID
        map[assistantID] = (map[assistantID] ?? []) + traces
        webPathByAssistantID = map
    }

    @MainActor
    private func mergeRecoveredWebEvidence(
        _ sources: [AIToolSource],
        detail: String?,
        into assistantID: UUID
    ) {
        if !sources.isEmpty {
            var map = webSourcesByAssistantID
            var merged = map[assistantID] ?? []
            for source in sources where !merged.contains(where: { $0.url == source.url }) {
                merged.append(source)
            }
            map[assistantID] = merged
            webSourcesByAssistantID = map
        }
        appendWebPaths(
            [
                WebResearchPathTrace(
                    tool: "web_search",
                    steps: [
                        .init(layer: .appRecovery, outcome: .success, detail: detail),
                    ],
                    winner: .appRecovery
                ),
            ],
            to: assistantID
        )
    }

    @discardableResult
    private func publishStreamSnapshot(
        buffer: AIStreamTextBuffer,
        assistantID: UUID,
        sessionID: UUID,
        persistToDisk: Bool,
        finalizeEmptyAsError: Bool = false
    ) -> String {
        let snapshot = buffer.snapshot()
        if !snapshot.reasoning.isEmpty {
            replaceReasoningPreview(snapshot.reasoning)
        }
        let split = AIThinkingExtractor.split(snapshot.content)
        if split.hasThinkingFence, !split.thinking.isEmpty {
            replaceReasoningPreview(split.thinking)
        }
        var displayContent = split.hasThinkingFence ? split.answer : snapshot.content
        // DeepSeek 等把 DSML tool_calls 泄漏进 content 时，落盘前归一成 meofind-actions 围栏。
        displayContent = AIActionDSMLNormalizer.normalize(displayContent)
        if finalizeEmptyAsError,
           displayContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            displayContent = L10n.AI.Chat.errorEmptyResponse
        }
        if !displayContent.isEmpty || finalizeEmptyAsError {
            sessions.updateMessage(
                id: assistantID,
                in: sessionID,
                content: displayContent,
                persistToDisk: persistToDisk
            )
        }
        return displayContent
    }

    private static func selectedSummary(
        for selectedPaths: [String],
        attachments: [AIPendingAttachment]
    ) -> String {
        let names: [String]
        if !selectedPaths.isEmpty {
            names = selectedPaths.map { ($0 as NSString).lastPathComponent }
        } else if !attachments.isEmpty {
            names = attachments.map(\.displayName)
        } else {
            return L10n.AI.Chat.workspaceNoSelection
        }
        if names.count <= 6 {
            return names.joined(separator: ", ")
        }
        let head = names.prefix(6).joined(separator: ", ")
        return "\(head) … (+\(names.count - 6))"
    }

    // MARK: - Guided Workflow (GWP)

    /// 按此执行：进入 running 并发送当前节点约束提示。
    func confirmGuidedWorkflowPlan(cwd: String = "", selectedPaths: [String] = []) {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        run.phase = .running
        run.unlockReadyNodes()
        run.currentNodeID = run.firstReadyNodeID
        if let id = run.currentNodeID {
            run.nodeStatuses[id] = .running
        }
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
        let ctx = deferredWorkflowContext
        let resolvedCwd = cwd.isEmpty ? (ctx?.cwd ?? lastWorkflowCwd) : cwd
        let resolvedSelected = selectedPaths.isEmpty
            ? (ctx?.selectedPaths ?? lastWorkflowSelectedPaths)
            : selectedPaths
        lastWorkflowCwd = resolvedCwd
        lastWorkflowSelectedPaths = resolvedSelected
        deferredWorkflowContext = DeferredSend(
            cwd: resolvedCwd,
            selectedPaths: resolvedSelected,
            skipPrivacyPrompt: true
        )
        let prompt = guidedWorkflowStartPrompt(run: run)
        if var mutable = activeGuidedWorkflowRun {
            let nodeID = mutable.currentNodeID ?? mutable.firstReadyNodeID
            if let nodeID {
                mutable.recordWirePrompt(nodeId: nodeID, prompt: prompt)
                activeGuidedWorkflowRun = mutable
            }
        }
        sendDraft(
            cwd: resolvedCwd,
            selectedPaths: resolvedSelected,
            skipPrivacyPrompt: true,
            skipModeAdvise: true,
            skipSkillAdvise: true,
            skipDeepAdvise: true,
            preserveVerifyRound: true,
            displayPromptOverride: L10n.AI.Workflow.startingExecution,
            hiddenFromUI: false,
            wireText: prompt,
            skipWorkflowPlanning: true
        )
    }

    /// 重新在线分析流程（跳过规则库）。
    func replanGuidedWorkflow(cwd: String = "", selectedPaths: [String] = []) {
        guard chatMode == .workflow || activeGuidedWorkflowRun != nil else { return }
        let goal = activeGuidedWorkflowRun?.goalHint
            ?? activeGuidedWorkflowRun?.definition?.goal
            ?? draft
        guard !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if var run = activeGuidedWorkflowRun {
            run.definition = nil
            run.nodeStatuses = [:]
            run.traces = [:]
            run.currentNodeID = nil
            run.phase = .planning
            run.planSource = nil
            activeGuidedWorkflowRun = run
        } else {
            beginGuidedWorkflowRunIfNeeded(goalHint: goal)
        }
        activeAcceptancePlan = nil
        deferredWorkflowContext = DeferredSend(
            cwd: cwd,
            selectedPaths: selectedPaths,
            skipPrivacyPrompt: true
        )
        startGuidedWorkflowPlanning(goal: goal, forceOnline: true)
    }

    func confirmGuidedWorkflowHumanGate(nodeID: String, cwd: String = "", selectedPaths: [String] = []) {
        guard var run = activeGuidedWorkflowRun else { return }
        AIWorkflowNodeEvaluator.confirmHumanGate(nodeID: nodeID, on: &run)
        if run.phase != .completed, let next = run.firstReadyNodeID {
            run.currentNodeID = next
        }
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
        if run.phase == .completed {
            handleGuidedWorkflowCompleted(run)
            return
        }
        scheduleGuidedWorkflowContinueOrGate(cwd: cwd, selectedPaths: selectedPaths)
    }

    /// 强制通过当前/指定节点（人工收口；记 forcePassed）。
    func forcePassGuidedWorkflowNode(nodeID: String, cwd: String = "", selectedPaths: [String] = []) {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        run.nodeStatuses[nodeID] = .passed
        run.recordForcePassed(nodeId: nodeID)
        run.phase = .running
        run.unlockReadyNodes()
        if run.allRequiredSatisfied {
            run.phase = .completed
            run.currentNodeID = nil
        } else {
            run.currentNodeID = run.firstReadyNodeID
        }
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
        if run.phase == .completed {
            handleGuidedWorkflowCompleted(run)
            return
        }
        scheduleGuidedWorkflowContinueOrGate(cwd: cwd, selectedPaths: selectedPaths)
    }

    /// 侧栏切换本 Run 推进模式（自动→手动取消待发 continue；手动→自动不偷跑当前 gate）。
    func setGuidedWorkflowAdvanceMode(_ mode: AIWorkflowAdvanceMode) {
        guard var run = activeGuidedWorkflowRun else { return }
        let previous = run.advanceMode
        run.setAdvanceMode(mode)
        if previous == .automatic, mode == .manual {
            workflowContinueGeneration &+= 1
        }
        activeGuidedWorkflowRun = run
    }

    /// 暂停自动连跑：等价切入手动流转（GWP-20 起与 pause 合并）。
    func pauseGuidedWorkflowAutoContinue() {
        setGuidedWorkflowAdvanceMode(.manual)
    }

    /// 恢复自动连跑并尝试推进当前就绪节点（用户显式点「继续」）。
    func resumeGuidedWorkflowAutoContinue(cwd: String = "", selectedPaths: [String] = []) {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        run.setAdvanceMode(.automatic)
        if run.phase == .awaitingAdvance {
            let amendment = run.awaitingAdvanceNodeID.flatMap { run.traces[$0]?.userAmendment } ?? ""
            activeGuidedWorkflowRun = run
            advanceGuidedWorkflowToNextNode(amendment: amendment, cwd: cwd, selectedPaths: selectedPaths)
            return
        }
        activeGuidedWorkflowRun = run
        guard run.phase == .running || run.phase == .verifying || run.phase == .repairLoop else { return }
        guard let next = run.currentNodeID ?? run.firstReadyNodeID else { return }
        let st = run.nodeStatuses[next] ?? .pending
        guard st == .ready || st == .running || st == .failed || st == .verifying else { return }
        if st == .failed {
            rerunGuidedWorkflowNode(nodeID: next, cwd: cwd, selectedPaths: selectedPaths)
            return
        }
        continueGuidedWorkflow(at: next, cwd: cwd, selectedPaths: selectedPaths)
    }

    /// 写入等待推进卡上的补注（随会话持久化）。
    func updateGuidedWorkflowAmendment(_ text: String) {
        guard var run = activeGuidedWorkflowRun,
              let nodeID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID
        else { return }
        let truncated = AIWorkflowNodeTrace.truncate(text, limit: AIWorkflowNodeTrace.maxAmendmentChars) ?? text
        run.upsertTrace(nodeId: nodeID) { trace in
            trace.userAmendment = truncated.isEmpty ? nil : truncated
        }
        activeGuidedWorkflowRun = run
    }

    /// 当前门禁节点的可编辑交付物列表（文本成果 + 文件）。
    func guidedWorkflowDeliverableItems() -> [AIGuidedWorkflowDeliverableIO.Item] {
        guard let run = activeGuidedWorkflowRun else { return [.outcomeText] }
        let nodeID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID ?? run.currentNodeID
        var items: [AIGuidedWorkflowDeliverableIO.Item] = [.outcomeText]
        if let nodeID {
            for path in run.resolvedDeliverablePaths(for: nodeID) {
                items.append(.file(path))
            }
        }
        return items
    }

    /// 读取交付物全文（文本成果来自 Trace；文件读磁盘）。
    func loadGuidedWorkflowDeliverable(_ item: AIGuidedWorkflowDeliverableIO.Item) -> String? {
        guard let run = activeGuidedWorkflowRun else { return nil }
        let nodeID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID
        switch item {
        case .outcomeText:
            guard let nodeID, let trace = run.traces[nodeID] else { return nil }
            if let edited = trace.editedOutcomeText, !edited.isEmpty { return edited }
            return trace.lastAssistantExcerpt
        case .file(let path):
            return AIGuidedWorkflowDeliverableIO.loadText(at: path)
        }
    }

    /// 保存交付物：文本成果写 Trace；文件写磁盘。
    @discardableResult
    func saveGuidedWorkflowDeliverable(
        _ item: AIGuidedWorkflowDeliverableIO.Item,
        content: String
    ) -> Bool {
        guard var run = activeGuidedWorkflowRun else { return false }
        let nodeID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID
        switch item {
        case .outcomeText:
            guard let nodeID else { return false }
            run.recordEditedOutcomeText(nodeId: nodeID, text: content)
            activeGuidedWorkflowRun = run
            return true
        case .file(let path):
            guard AIWorkflowNodeTrace.isEditableDeliverable(path: path) else {
                showToast(L10n.AI.Workflow.deliverableNotEditable)
                return false
            }
            do {
                try AIGuidedWorkflowDeliverableIO.saveText(content, to: path)
                if let nodeID {
                    run.mergeDeliverablePaths(nodeId: nodeID, paths: [path])
                    run.upsertTrace(nodeId: nodeID) { $0.amendedAt = Date() }
                    activeGuidedWorkflowRun = run
                }
                return true
            } catch {
                showToast(L10n.AI.Workflow.deliverableSaveFailed)
                return false
            }
        }
    }

    /// 手动推进下一步：先保存当前交付物编辑 → 补注 → 发下一节点。
    func advanceGuidedWorkflowToNextNode(
        amendment: String? = nil,
        pendingDeliverable: AIGuidedWorkflowDeliverableIO.Item? = nil,
        pendingContent: String? = nil,
        cwd: String = "",
        selectedPaths: [String] = []
    ) {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        guard !isStreaming else { return }
        if let pendingDeliverable, let pendingContent {
            _ = saveGuidedWorkflowDeliverable(pendingDeliverable, content: pendingContent)
            run = activeGuidedWorkflowRun ?? run
        }
        let gateID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID
        if let gateID, let amendment {
            run.recordUserAmendment(nodeId: gateID, text: amendment)
        } else if let gateID {
            run.upsertTrace(nodeId: gateID) { $0.awaitingAdvance = false }
        }
        run.awaitingAdvanceNodeID = nil
        run.phase = .running
        run.unlockReadyNodes()
        if run.allRequiredSatisfied {
            run.phase = .completed
            run.currentNodeID = nil
            activeGuidedWorkflowRun = run
            projectWorkflowRunToAcceptancePlan()
            handleGuidedWorkflowCompleted(run)
            return
        }
        let next = run.currentNodeID ?? run.firstReadyNodeID
        guard let next else {
            activeGuidedWorkflowRun = run
            return
        }
        run.currentNodeID = next
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
        continueGuidedWorkflow(at: next, cwd: cwd, selectedPaths: selectedPaths)
    }

    /// 在 Finder 中显示本步相关交付物路径。
    func revealGuidedWorkflowDeliverables() {
        guard let run = activeGuidedWorkflowRun else { return }
        let nodeID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID ?? run.currentNodeID
        let paths = nodeID.map { run.resolvedDeliverablePaths(for: $0) } ?? []
        let urls = paths.map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else {
            showToast(L10n.AI.Workflow.noDeliverables)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// 刷新当前节点 Check 证据摘要写入 Trace（不重跑模型）。
    func refreshGuidedWorkflowEvidence(from parsed: AILocalActionResultParser.Parsed? = nil) {
        guard var run = activeGuidedWorkflowRun,
              let definition = run.definition
        else { return }
        let nodeID = run.awaitingAdvanceNodeID
            ?? run.currentNodeID
            ?? run.lastPassedNodeID
            ?? run.firstReadyNodeID
        guard let nodeID, let node = definition.node(id: nodeID) else { return }
        if let parsed {
            let evidence = AITaskAcceptanceEvidence(parsed: parsed)
            let refreshed = AIWorkflowNodeEvaluator.refreshCheckTraces(
                checkIds: node.verify.checkIds,
                evidence: evidence,
                actionsHint: node.actionsHint,
                parsed: parsed
            )
            run.mergeDeliverablePaths(
                nodeId: nodeID,
                paths: AIGuidedWorkflowDeliverableIO.paths(from: parsed)
            )
            run.upsertTrace(nodeId: nodeID) { trace in
                trace.lastCheckResults = refreshed.checkTraces
                trace.lastEvidenceExcerpt = AIWorkflowNodeTrace.truncate(
                    refreshed.evidenceExcerpt,
                    limit: AIWorkflowNodeTrace.maxExcerptChars
                )
            }
            activeGuidedWorkflowRun = run
        } else {
            showToast(L10n.AI.Workflow.refreshEvidenceHint)
        }
    }

    /// 重跑失败节点：本节点与下游重置，上游保持。
    func rerunGuidedWorkflowNode(nodeID: String, cwd: String = "", selectedPaths: [String] = []) {
        guard var run = activeGuidedWorkflowRun, let definition = run.definition else { return }
        let downstream = Self.downstreamNodeIDs(of: nodeID, in: definition)
        run.nodeStatuses[nodeID] = .ready
        for id in downstream {
            let st = run.nodeStatuses[id] ?? .pending
            if st != .passed {
                run.nodeStatuses[id] = .pending
            }
        }
        run.unlockReadyNodes()
        run.nodeStatuses[nodeID] = .ready
        run.currentNodeID = nodeID
        run.phase = .running
        run.awaitingAdvanceNodeID = nil
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
        continueGuidedWorkflow(at: nodeID, cwd: cwd, selectedPaths: selectedPaths)
    }


    private static func downstreamNodeIDs(of root: String, in definition: AIWorkflowDefinition) -> Set<String> {
        var result: Set<String> = []
        var queue = [root]
        while let current = queue.popLast() {
            for node in definition.nodes where node.dependsOn.contains(current) {
                if result.insert(node.id).inserted {
                    queue.append(node.id)
                }
            }
        }
        return result
    }

    /// 节点通过后：自动模式发 continue；手动模式进入 awaiting_advance。
    private func scheduleGuidedWorkflowContinueOrGate(cwd: String, selectedPaths: [String]) {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        guard run.phase != .completed, run.phase != .exhausted, run.phase != .cancelled else { return }
        guard let next = run.currentNodeID ?? run.firstReadyNodeID else { return }
        let nextStatus = run.nodeStatuses[next] ?? .pending
        guard nextStatus == .ready || nextStatus == .running else { return }

        if run.shouldAutoAdvanceAfterPass {
            activeGuidedWorkflowRun = run
            continueGuidedWorkflow(at: next, cwd: cwd, selectedPaths: selectedPaths)
            return
        }
        // 手动：失败 repair 不经此路径；此处仅「通过 → 下一节点」。
        run.enterAwaitingAdvance(passedNodeID: run.lastPassedNodeID)
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
    }

    private func continueGuidedWorkflow(at nodeID: String, cwd: String, selectedPaths: [String]) {
        guard var run = activeGuidedWorkflowRun else { return }
        let resolvedCwd = cwd.isEmpty ? lastWorkflowCwd : cwd
        let resolvedSelected = selectedPaths.isEmpty ? lastWorkflowSelectedPaths : selectedPaths
        lastWorkflowCwd = resolvedCwd
        lastWorkflowSelectedPaths = resolvedSelected
        let prompt = guidedWorkflowContinuePrompt(run: run, nodeID: nodeID)
        run.recordWirePrompt(nodeId: nodeID, prompt: prompt)
        activeGuidedWorkflowRun = run
        let generation = workflowContinueGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self, !self.isStreaming else { return }
            guard self.workflowContinueGeneration == generation else { return }
            guard self.activeGuidedWorkflowRun?.advanceMode == .automatic
                || self.activeGuidedWorkflowRun?.phase == .running
                || self.activeGuidedWorkflowRun?.phase == .verifying
                || self.activeGuidedWorkflowRun?.phase == .repairLoop
            else { return }
            self.sendDraft(
                cwd: resolvedCwd,
                selectedPaths: resolvedSelected,
                skipPrivacyPrompt: true,
                skipModeAdvise: true,
                skipSkillAdvise: true,
                skipDeepAdvise: true,
                preserveVerifyRound: true,
                displayPromptOverride: L10n.AI.Workflow.continuingNode,
                hiddenFromUI: false,
                wireText: prompt,
                skipWorkflowPlanning: true
            )
        }
    }

    /// 确认卡切换规则库候选。
    func selectWorkflowRuleMatch(id: UUID) {
        guard let match = workflowRuleMatches.first(where: { $0.id == id }) else { return }
        selectedWorkflowRuleMatchID = id
        applyGuidedWorkflowPlan(
            AIWorkflowPlanner.Outcome(
                definition: match.rule.definition,
                source: "rule:\(match.rule.id.uuidString)",
                diagnostics: nil
            ),
            matchedRuleID: match.rule.id
        )
    }

    /// 将当前成功流程写入规则库。
    @discardableResult
    func saveCurrentWorkflowAsRule(updateExistingID: UUID? = nil) -> Bool {
        guard let run = activeGuidedWorkflowRun else { return false }
        let saved = AIWorkflowRuleStore.shared.importFromRun(run, asUpdateOf: updateExistingID)
        workflowSavePromptVisible = false
        if saved != nil {
            showToast(L10n.AI.Workflow.ruleSavedToast)
            return true
        }
        return false
    }

    func dismissWorkflowSavePrompt() {
        workflowSavePromptVisible = false
    }

    private func startGuidedWorkflowPlanning(goal: String, forceOnline: Bool = false) {
        workflowPlanTask?.cancel()
        workflowSavePromptVisible = false
        if var run = activeGuidedWorkflowRun {
            run.phase = .planning
            run.goalHint = goal
            activeGuidedWorkflowRun = run
        } else {
            activeGuidedWorkflowRun = AIGuidedWorkflowRun(
                phase: .planning,
                goalHint: goal,
                advanceMode: workflowDefaultAdvanceMode
            )
        }
        isPlanningGuidedWorkflow = true

        // 规则库优先（除非强制在线 / 偏好关闭）。
        if !forceOnline, workflowPreferRuleLibrary {
            let matches = AIWorkflowRuleStore.shared.match(
                goal: goal,
                threshold: workflowRuleMatchThreshold
            )
            workflowRuleMatches = matches
            if let best = matches.first {
                selectedWorkflowRuleMatchID = best.id
                applyGuidedWorkflowPlan(
                    AIWorkflowPlanner.Outcome(
                        definition: best.rule.definition,
                        source: "rule:\(best.rule.id.uuidString)",
                        diagnostics: nil
                    ),
                    matchedRuleID: best.id
                )
                return
            }
        } else {
            workflowRuleMatches = []
            selectedWorkflowRuleMatchID = nil
        }

        guard let pair = effectiveModelPair else {
            applyGuidedWorkflowPlan(
                AIWorkflowPlanner.Outcome(
                    definition: AIWorkflowBuiltinTemplates.webLocalHTML(goal: goal),
                    source: "builtin_fallback",
                    diagnostics: "no_model"
                )
            )
            return
        }
        let apiKey = providers.apiKey(for: pair.0.id)
        let provider = pair.0
        let model = pair.1
        workflowPlanTask = Task { @MainActor [weak self] in
            let outcome = await AIWorkflowPlanner.plan(
                goal: goal,
                provider: provider,
                model: model,
                apiKey: apiKey
            )
            guard let self, !Task.isCancelled else { return }
            self.applyGuidedWorkflowPlan(outcome)
        }
    }

    private func applyGuidedWorkflowPlan(
        _ outcome: AIWorkflowPlanner.Outcome,
        matchedRuleID: UUID? = nil
    ) {
        isPlanningGuidedWorkflow = false
        var run = activeGuidedWorkflowRun ?? AIGuidedWorkflowRun(
            goalHint: outcome.definition.goal,
            advanceMode: workflowDefaultAdvanceMode
        )
        run.applyDefinition(outcome.definition, source: outcome.source)
        run.phase = .awaitingUserConfirm
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()
        if let matchedRuleID {
            AIWorkflowRuleStore.shared.recordUse(id: matchedRuleID)
        }
        if let diagnostics = outcome.diagnostics, diagnostics == "planner_fallback" || diagnostics == "no_model" {
            showToast(L10n.AI.Workflow.fallbackToast)
        }
        if workflowAutoStartAfterPlan {
            let ctx = deferredWorkflowContext
            confirmGuidedWorkflowPlan(
                cwd: ctx?.cwd ?? "",
                selectedPaths: ctx?.selectedPaths ?? []
            )
        }
    }

    private func handleGuidedWorkflowCompleted(_ run: AIGuidedWorkflowRun) {
        archiveGuidedWorkflowSnapshot(run)
        if let source = run.planSource, source.hasPrefix("rule:") {
            let idString = String(source.dropFirst("rule:".count))
            if let id = UUID(uuidString: idString) {
                AIWorkflowRuleStore.shared.recordSuccess(id: id)
            }
        }
        if workflowAutoSaveOnSuccess {
            _ = AIWorkflowRuleStore.shared.importFromRun(run)
            showToast(L10n.AI.Workflow.ruleSavedToast)
            workflowSavePromptVisible = false
        } else if didOfferWorkflowSaveForRunID != run.id {
            didOfferWorkflowSaveForRunID = run.id
            workflowSavePromptVisible = true
        }
    }

    private func archiveGuidedWorkflowSnapshot(_ run: AIGuidedWorkflowRun) {
        let snap = AIGuidedWorkflowRunSnapshot(from: run, sessionID: activeSessionID)
        AIWorkflowRuleStore.shared.appendSnapshot(snap)
    }

    private func projectWorkflowRunToAcceptancePlan() {
        guard let run = activeGuidedWorkflowRun, let definition = run.definition else { return }
        var projected = AIWorkflowTAPProjector.makePlan(
            from: definition,
            nodeStatuses: run.nodeStatuses,
            maxRounds: taskAcceptanceMaxRounds,
            relatedAssistantMessageID: activeAcceptancePlan?.relatedAssistantMessageID,
            currentNodeID: run.currentNodeID
        )
        projected.round = activeAcceptancePlan?.round ?? projected.round
        projected.didFinalize = activeAcceptancePlan?.didFinalize ?? false
        projected.isExhausted = activeAcceptancePlan?.isExhausted ?? false
        activeAcceptancePlan = projected
    }

    private func markGuidedWorkflowCurrentNodeRunning() {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        guard run.phase == .running || run.phase == .verifying || run.phase == .repairLoop else { return }
        let id = run.currentNodeID ?? run.firstReadyNodeID
        guard let id else { return }
        let st = run.nodeStatuses[id] ?? .pending
        if st == .ready || st == .pending {
            run.nodeStatuses[id] = .running
            run.currentNodeID = id
            activeGuidedWorkflowRun = run
            projectWorkflowRunToAcceptancePlan()
        }
    }

    /// 助手回合结束：若当前为分析类纯文本节点且无 meofind-actions，自动通过并续跑下一节点。
    private func advanceGuidedWorkflowAfterAssistantReplyIfNeeded(
        assistantContent: String,
        cwd: String,
        selectedPaths: [String],
        assistantMessageID: UUID? = nil
    ) {
        guard var run = activeGuidedWorkflowRun, run.definition != nil else { return }
        guard run.phase == .running || run.phase == .verifying || run.phase == .repairLoop else { return }

        if let nodeID = run.currentNodeID {
            run.recordAssistantReply(
                nodeId: nodeID,
                excerpt: assistantContent,
                messageID: assistantMessageID
            )
            activeGuidedWorkflowRun = run
        }

        // 本回合已产出可执行动作：交给本机应用 / TAP 路径推进，避免抢先标 passed。
        if !AIActionParser.parseSuggestions(from: assistantContent).isEmpty {
            return
        }
        guard AIWorkflowNodeEvaluator.advanceAfterTextOnlyReply(on: &run) else { return }
        activeGuidedWorkflowRun = run
        projectWorkflowRunToAcceptancePlan()

        if run.phase == .completed {
            handleGuidedWorkflowCompleted(run)
            return
        }

        scheduleGuidedWorkflowContinueOrGate(cwd: cwd, selectedPaths: selectedPaths)
    }

    private func guidedWorkflowStartPrompt(run: AIGuidedWorkflowRun) -> String {
        AIGuidedWorkflowPromptBuilder.startPrompt(
            run: run,
            preamble: L10n.AI.Workflow.executionSystemPreamble
        )
    }

    private func guidedWorkflowContinuePrompt(run: AIGuidedWorkflowRun, nodeID: String) -> String {
        AIGuidedWorkflowPromptBuilder.continuePrompt(
            run: run,
            nodeID: nodeID,
            preamble: L10n.AI.Workflow.executionSystemPreamble
        )
    }

    private func guidedWorkflowExecutionHint() -> String? {
        guard let run = activeGuidedWorkflowRun,
              let definition = run.definition,
              run.phase == .running || run.phase == .verifying || run.phase == .repairLoop
        else { return nil }
        let current = run.currentNodeID ?? run.firstReadyNodeID ?? ""
        let status = current.isEmpty ? "" : (run.nodeStatuses[current]?.rawValue ?? "")
        let kind = definition.node(id: current)?.kind.rawValue ?? ""
        let node = definition.node(id: current)
        let textOnlyNote: String = {
            if let node,
               AIWorkflowNodeEvaluator.canAdvanceWithoutLocalAction(node) {
                return " Text-only node: finish in this reply; app auto-advances (do not wait for verification)."
            }
            return " Prefer meofind-actions in this reply when files/preview/shell checks are required."
        }()
        let verifyNote: String = {
            guard let node else { return "" }
            return " \(AIGuidedWorkflowPromptBuilder.verifyLine(node.verify))."
        }()
        return """
        [Guided Workflow] goal=\(definition.goal); current_node=\(current) (\(kind)/\(status)); phase=\(run.phase.rawValue).\
        Only complete the current node.\(textOnlyNote)\(verifyNote)
        """
    }

    // MARK: - Skills

    private func prepareSkillsAndContinueSend(
        prompt: String,
        cwd: String,
        selectedPaths: [String],
        autoSwitchNotice: String?,
        displayPromptOverride: String?,
        hiddenFromUI: Bool,
        preserveVerifyRound: Bool
    ) async {
        if Task.isCancelled { return }

        // 启发式仅作 AI 超时/失败兜底；正式决策走「意图 + 目录关键词」判定轮。
        let heuristic = SkillIntentMatcher.matchLocally(
            prompt: prompt,
            store: skills,
            chatMode: chatMode,
            skipIfSlashExpanded: false
        )
        var result = heuristic

        isMatchingSkills = true
        defer { isMatchingSkills = false }

        // 本机目录很薄时，按意图在线补搜 SkillHub，再交给 AI 判定（不全量同步 27 万条）。
        _ = await skills.liveSearchAndUpsertCatalog(forPrompt: prompt)

        let candidates = SkillIntentMatcher.buildCandidatePool(
            prompt: prompt,
            store: skills,
            chatMode: chatMode
        )

        if let pair = effectiveModelPair, !candidates.isEmpty {
            let apiKey = providers.apiKey(for: pair.0.id)
            let judged = await withTaskGroup(of: SkillMatchResult?.self) { group in
                group.addTask {
                    await SkillIntentMatcher.judgeWithAI(
                        prompt: prompt,
                        candidates: candidates,
                        provider: pair.0,
                        model: pair.1,
                        apiKey: apiKey,
                        fallback: heuristic
                    )
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: SkillIntentMatcher.matchTimeoutNanoseconds)
                    return nil
                }
                var chosen: SkillMatchResult?
                for await item in group {
                    if let item {
                        chosen = item
                        group.cancelAll()
                        break
                    }
                }
                return chosen
            }
            // 超时：退回启发式（可能为 none，宁可不推也不乱推）。
            result = judged ?? heuristic
        }

        if Task.isCancelled { return }

        let threshold = skills.autoConfidence
        switch skills.matchMode {
        case .off:
            break
        case .suggest:
            // 仅当明确 needSkill 且有可展示目标时弹窗；禁止「否决理由 + 无关目录技能」组合。
            if SkillIntentMatcher.shouldPresentSuggestion(result) {
                skillSuggestion = SkillSuggestion(result: result, promptSnapshot: prompt)
                return
            }
        case .auto:
            if result.needSkill, result.confidence >= threshold, let primary = result.primary {
                pendingSkillIDs = [primary.id]
                showToast(L10n.AI.Skills.autoAttached(primary.name))
            } else if SkillIntentMatcher.shouldPresentSuggestion(result) {
                skillSuggestion = SkillSuggestion(result: result, promptSnapshot: prompt)
                return
            }
        }

        if let autoSwitchNotice {
            showToast(autoSwitchNotice)
        }
        sendDraft(
            cwd: cwd,
            selectedPaths: selectedPaths,
            skipPrivacyPrompt: true,
            skipModeAdvise: true,
            skipSkillAdvise: true,
            skipDeepAdvise: true,
            forcedSkillIDs: pendingSkillIDs,
            preserveVerifyRound: preserveVerifyRound,
            displayPromptOverride: displayPromptOverride,
            hiddenFromUI: hiddenFromUI
        )
    }

    private func skillInjectionBlock(ids: [String]) -> String? {
        let unique = Array(ids.prefix(2))
        guard !unique.isEmpty else { return nil }
        var blocks: [String] = []
        for id in unique {
            guard let manifest = skills.installed.first(where: { $0.id == id })
                    ?? skills.matchableRecords.first(where: { $0.id == id }),
                  let body = skills.readSkillBody(id: id) else {
                continue
            }
            blocks.append(SkillAttachment.instructionBlock(for: manifest, body: body))
        }
        guard !blocks.isEmpty else { return nil }
        return blocks.joined(separator: "\n\n")
    }
}
