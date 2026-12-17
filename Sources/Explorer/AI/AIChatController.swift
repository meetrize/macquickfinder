import AppKit
import Combine
import Foundation
import FileList

/// AI 面板会话状态与发送编排。
@MainActor
final class AIChatController: ObservableObject {
    static let shared = AIChatController(
        sessions: AISessionStore.shared,
        providers: AIProviderStore.shared
    )

    @Published private(set) var activeSessionID: UUID?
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
    @Published var autoSwitchChatMode: Bool {
        didSet {
            UserDefaults.standard.set(autoSwitchChatMode, forKey: AppPreferences.AI.autoSwitchChatMode)
        }
    }
    /// 应用「应用建议」前是否需要确认；关闭后自动应用且跳过非破坏性确认。
    @Published var requireActionApproval: Bool {
        didSet {
            UserDefaults.standard.set(requireActionApproval, forKey: AppPreferences.AI.requireActionApproval)
        }
    }
    /// 面板手动选中的模型；`nil` 表示跟随当前任务模式的默认槽。
    @Published private(set) var modelOverride: AIModelRef?

    let sessions: AISessionStore
    let providers: AIProviderStore

    private var streamTask: Task<Void, Never>?
    private var deferredSend: DeferredSend?

    private struct DeferredSend {
        var cwd: String
        var selectedPaths: [String]
        var skipPrivacyPrompt: Bool
    }

    init(sessions: AISessionStore, providers: AIProviderStore) {
        self.sessions = sessions
        self.providers = providers
        if let raw = UserDefaults.standard.string(forKey: AppPreferences.AI.lastChatMode),
           let mode = AIChatMode(rawValue: raw) {
            self.chatMode = mode
        } else {
            self.chatMode = .ask
        }
        self.autoSwitchChatMode = UserDefaults.standard.bool(forKey: AppPreferences.AI.autoSwitchChatMode)
        if UserDefaults.standard.object(forKey: AppPreferences.AI.requireActionApproval) == nil {
            self.requireActionApproval = true
        } else {
            self.requireActionApproval = UserDefaults.standard.bool(
                forKey: AppPreferences.AI.requireActionApproval
            )
        }
        if let first = sessions.sessions.first {
            activeSessionID = first.id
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

    /// 本机结果自动追问上限（失败修复 + 成功解读共用）。
    static let maxPreviewVerifyAutoRounds = 3

    /// 当前会话已自动追问次数（达上限后停在手动按钮）。
    @Published private(set) var previewVerifyAutoRound: Int = 0
    /// 已用尽自动追问，UI 可提示「已自动重试 N 次」。
    @Published private(set) var didExhaustPreviewVerifyAutoRounds: Bool = false
    /// 已自动跟进过的 localAction，防止同结果重入。
    private var autoContinuedLocalActionIDs: Set<UUID> = []

    /// 本机结果跟进意图：修复失败 vs 成功后解读。
    enum LocalActionContinueKind: Equatable, Sendable {
        case repair
        case synthesize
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
        let followKind: LocalActionContinueKind
        if parsed.needsAIIntervention {
            followKind = .repair
        } else if parsed.needsObservationSynthesis {
            followKind = .synthesize
        } else {
            previewVerifyAutoRound = 0
            didExhaustPreviewVerifyAutoRounds = false
            return
        }
        guard allowAutoVerifyContinue, !isStreaming else { return }
        guard !autoContinuedLocalActionIDs.contains(message.id) else { return }
        if previewVerifyAutoRound < Self.maxPreviewVerifyAutoRounds {
            previewVerifyAutoRound += 1
            didExhaustPreviewVerifyAutoRounds = false
            autoContinuedLocalActionIDs.insert(message.id)
            Task { @MainActor in
                self.continueFromLocalActionResult(
                    message,
                    cwd: cwd,
                    selectedPaths: selectedPaths,
                    isAutomatic: true,
                    kind: followKind
                )
            }
        } else {
            didExhaustPreviewVerifyAutoRounds = true
        }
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
        // 手动点「继续 / 解读」：开启新的自动额度。
        if !isAutomatic {
            previewVerifyAutoRound = 0
            didExhaustPreviewVerifyAutoRounds = false
        }
        let instruction: String
        let displayOverride: String?
        let hideBubble: Bool
        switch kind {
        case .repair:
            instruction = L10n.AI.Actions.askAIContinuePrompt + "\n\n" + message.content
            displayOverride = isAutomatic ? L10n.AI.Actions.askAIContinue : nil
            hideBubble = isAutomatic
        case .synthesize:
            instruction = L10n.AI.Actions.askAISynthesizePrompt + "\n\n" + message.content
            displayOverride = L10n.AI.Actions.askAISynthesizeDisplay
            hideBubble = isAutomatic
        }
        draft = instruction
        sendDraft(
            cwd: cwd,
            selectedPaths: selectedPaths,
            skipModeAdvise: true,
            preserveVerifyRound: true,
            displayPromptOverride: displayOverride,
            hiddenFromUI: hideBubble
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
    func allowAutoApply(for messageID: UUID) {
        actionAutoApplyEligibleMessageIDs.insert(messageID)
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
    }

    /// 将磁盘中已有助手消息标为不可自动应用（关闭应用 = 放弃未跑完的任务）。
    func abandonHistoricalActionAutoApply() {
        for session in sessions.sessions {
            for message in session.messages where message.role == .assistant {
                if actionAutoApplyEligibleMessageIDs.contains(message.id) {
                    continue
                }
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

    private func clearActionApplyState() {
        actionSuggestionsByMessageID = [:]
        actionApplyAttemptedMessageIDs = []
        actionApplyInFlightMessageIDs = []
        actionAutoApplyEligibleMessageIDs = []
        resetPreviewVerifyAutoRounds()
    }

    func ensureSession() {
        if let activeSessionID, sessions.session(id: activeSessionID) != nil { return }
        let session = sessions.createSession()
        activeSessionID = session.id
    }

    func selectSession(id: UUID) {
        stopStreaming()
        activeSessionID = id
        errorMessage = nil
        warningMessage = nil
        clearModeSuggestion()
        clearActionApplyState()
    }

    func newSession() {
        stopStreaming()
        clearActionApplyState()
        let session = sessions.createSession()
        activeSessionID = session.id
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
        clearStreamingPreviewState()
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
        preserveVerifyRound: Bool = false,
        displayPromptOverride: String? = nil,
        hiddenFromUI: Bool = false
    ) {
        if !preserveVerifyRound {
            resetPreviewVerifyAutoRounds()
        }
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let expanded = AISlashCommand.expandIfNeeded(text, files: selectedPaths, cwd: cwd) {
            text = expanded
            if !selectedPaths.isEmpty {
                addAttachments(paths: selectedPaths)
            }
        }
        draft = text
        guard canSend else { return }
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

        guard let pair = effectiveModelPair else {
            errorMessage = L10n.AI.Chat.errorNoProvider
            return
        }
        let provider = pair.0
        let model = pair.1
        let apiKey = providers.apiKey(for: provider.id)
        let supportsVision = model.capabilities.contains(.vision)

        let attachmentsSnapshot = pendingAttachments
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

        draft = ""
        pendingAttachments = []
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
        deferredSend = nil

        let userMessage = AIChatMessage(
            role: .user,
            content: userContent,
            attachmentNames: attachmentsSnapshot.map(\.displayName),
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

        var history = (sessions.session(id: sessionID)?.messages ?? [])
            .filter { $0.id != assistantID }
            .map { $0.asRequestMessage() }
        if !images.isEmpty, let last = history.indices.last, history[last].role == .user {
            history[last].images = images
        }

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
                await MainActor.run {
                    let finalContent = self.publishStreamSnapshot(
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
                        completionChars: finalContent.count
                    )
                    if !finalContent.isEmpty {
                        self.allowAutoApply(for: assistantID)
                    }
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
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
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                }
            }
        }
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
}
