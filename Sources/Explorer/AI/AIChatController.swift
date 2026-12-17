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
    }

    func newSession() {
        stopStreaming()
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
        skipModeAdvise: Bool = false
    ) {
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

        var displayPrompt = text
        if displayPrompt.isEmpty && !attachmentsSnapshot.isEmpty {
            displayPrompt = L10n.AI.Chat.defaultAttachmentPrompt
        }

        var userContent = displayPrompt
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
            displayPrompt: displayPrompt,
            contextMeta: AIMessageContextMeta(
                cwd: cwd,
                selectedSummary: selectedSummary,
                modeTitle: chatMode.title,
                includesProtocolHint: true
            )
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
            .map { AIChatRequestMessage(role: $0.role, content: $0.content) }
        if !images.isEmpty, let last = history.indices.last, history[last].role == .user {
            history[last].images = images
        }

        streamTask = Task { [weak self] in
            guard let self else { return }
            var assembled = ""
            var lastPublishedContentCount = 0
            do {
                try await AIChatService.streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    messages: history
                ) { delta in
                    Task { @MainActor in
                        if !delta.reasoning.isEmpty {
                            self.appendReasoningPreview(delta.reasoning)
                        }
                        if !delta.content.isEmpty {
                            assembled += delta.content
                        }
                        guard !delta.content.isEmpty || assembled.isEmpty else { return }

                        let split = AIThinkingExtractor.split(assembled)
                        if split.hasThinkingFence, !split.thinking.isEmpty {
                            self.replaceReasoningPreview(split.thinking)
                        }
                        let displayContent = split.hasThinkingFence ? split.answer : assembled
                        guard !displayContent.isEmpty else { return }

                        // 正文更新节流，降低列表刷新频率；思考预览走独立 @Published（有长度上限）。
                        let grew = displayContent.count - lastPublishedContentCount
                        let shouldPublish = displayContent.count < 48 || grew >= 20
                        guard shouldPublish else { return }
                        lastPublishedContentCount = displayContent.count

                        let shouldPersist = displayContent.count < 32 || displayContent.count % 80 == 0
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: displayContent,
                            persistToDisk: shouldPersist
                        )
                    }
                }
                await MainActor.run {
                    let finalSplit = AIThinkingExtractor.split(assembled)
                    let finalContent = finalSplit.hasThinkingFence ? finalSplit.answer : assembled
                    if finalContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: L10n.AI.Chat.errorEmptyResponse
                        )
                    } else {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: finalContent,
                            persistToDisk: true
                        )
                    }
                    let promptChars = history.reduce(0) { $0 + $1.content.count }
                    AIUsageStore.shared.record(
                        providerName: provider.displayName,
                        modelID: model.modelID,
                        promptChars: promptChars,
                        completionChars: finalContent.count
                    )
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                }
            } catch is CancellationError {
                await MainActor.run {
                    let finalSplit = AIThinkingExtractor.split(assembled)
                    let finalContent = finalSplit.hasThinkingFence ? finalSplit.answer : assembled
                    if !finalContent.isEmpty {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: finalContent,
                            persistToDisk: true
                        )
                    }
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                }
            } catch {
                await MainActor.run {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    let finalSplit = AIThinkingExtractor.split(assembled)
                    let finalContent = finalSplit.hasThinkingFence ? finalSplit.answer : assembled
                    if finalContent.isEmpty {
                        self.sessions.updateMessage(id: assistantID, in: sessionID, content: message)
                    } else {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: finalContent,
                            persistToDisk: true
                        )
                    }
                    self.errorMessage = message
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                    self.clearStreamingPreviewState()
                }
            }
        }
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
