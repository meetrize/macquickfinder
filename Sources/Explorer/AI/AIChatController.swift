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
    @Published private(set) var streamingAssistantID: UUID?

    let sessions: AISessionStore
    let providers: AIProviderStore

    private var streamTask: Task<Void, Never>?

    init(sessions: AISessionStore, providers: AIProviderStore) {
        self.sessions = sessions
        self.providers = providers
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
        if let pair = providers.resolvedModel(for: .global) {
            return "\(pair.0.displayName) / \(pair.1.displayName)"
        }
        return L10n.AI.Chat.noModel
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
    }

    func newSession() {
        stopStreaming()
        let session = sessions.createSession()
        activeSessionID = session.id
        draft = ""
        pendingAttachments = []
        errorMessage = nil
        warningMessage = nil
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
        let supportsVision = providers.resolvedModel(for: .global)?.1.capabilities.contains(.vision) == true
            || providers.resolvedModel(for: .vision)?.1.capabilities.contains(.vision) == true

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

    func sendDraft(cwd: String = "", selectedPaths: [String] = [], skipPrivacyPrompt: Bool = false) {
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let expanded = AISlashCommand.expandIfNeeded(text, files: selectedPaths, cwd: cwd) {
            text = expanded
            // Slash 默认把当前选区也挂上 chip（若尚未添加）。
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

        // 有图时优先视觉默认模型，否则全局。
        let wantsVision = pendingAttachments.contains { $0.kind == .image }
        let pair = (wantsVision ? providers.resolvedModel(for: .vision) : nil)
            ?? providers.resolvedModel(for: .global)
        guard let pair else {
            errorMessage = L10n.AI.Chat.errorNoProvider
            return
        }
        let provider = pair.0
        let model = pair.1
        let apiKey = providers.apiKey(for: provider.id)
        let supportsVision = model.capabilities.contains(.vision)

        let attachmentsSnapshot = pendingAttachments
        let resolved = AIAttachmentResolver.resolve(
            attachments: attachmentsSnapshot,
            supportsVision: supportsVision
        )
        let textBlocks = resolved.compactMap { part -> String? in
            if case .textBlock(let block) = part { return block }
            return nil
        }
        let images = resolved.compactMap { part -> AIChatImagePayload? in
            if case .image(let image) = part { return image }
            return nil
        }

        var userContent = text
        if userContent.isEmpty && !attachmentsSnapshot.isEmpty {
            userContent = L10n.AI.Chat.defaultAttachmentPrompt
        }
        if !textBlocks.isEmpty {
            let context = textBlocks.joined(separator: "\n\n---\n\n")
            userContent = context + "\n\n" + userContent
        }

        draft = ""
        pendingAttachments = []
        errorMessage = nil
        warningMessage = nil

        let userMessage = AIChatMessage(
            role: .user,
            content: userContent,
            attachmentNames: attachmentsSnapshot.map(\.displayName)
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
        isStreaming = true

        var history = (sessions.session(id: sessionID)?.messages ?? [])
            .filter { $0.id != assistantID }
            .map { AIChatRequestMessage(role: $0.role, content: $0.content) }
        // 把本轮图片挂在最后一条 user 消息上（OpenAI 多模态）。
        if !images.isEmpty, let last = history.indices.last, history[last].role == .user {
            history[last].images = images
        }

        streamTask = Task { [weak self] in
            guard let self else { return }
            var assembled = ""
            do {
                try await AIChatService.streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    messages: history
                ) { delta in
                    Task { @MainActor in
                        assembled += delta
                        let shouldPersist = assembled.count < 32 || assembled.count % 80 == 0
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: assembled,
                            persistToDisk: shouldPersist
                        )
                    }
                }
                await MainActor.run {
                    if assembled.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: L10n.AI.Chat.errorEmptyResponse
                        )
                    } else {
                        self.sessions.updateMessage(
                            id: assistantID,
                            in: sessionID,
                            content: assembled,
                            persistToDisk: true
                        )
                    }
                    let promptChars = history.reduce(0) { $0 + $1.content.count }
                    AIUsageStore.shared.record(
                        providerName: provider.displayName,
                        modelID: model.modelID,
                        promptChars: promptChars,
                        completionChars: assembled.count
                    )
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                }
            } catch {
                await MainActor.run {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    if assembled.isEmpty {
                        self.sessions.updateMessage(id: assistantID, in: sessionID, content: message)
                    }
                    self.errorMessage = message
                    self.isStreaming = false
                    self.streamingAssistantID = nil
                    self.streamTask = nil
                }
            }
        }
    }
}
