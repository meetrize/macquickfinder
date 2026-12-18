import Foundation

/// 处理来自 `meofind ai` 的 Socket 请求：写入会话、流式调用模型。
@MainActor
enum AICLIRequestHandler {
    static func handle(
        _ request: AISocketAIRequest,
        onDelta: @escaping @Sendable (String) -> Void
    ) async -> AISocketEnvelope {
        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty || !request.files.isEmpty else {
            return .error(id: request.id, message: L10n.AI.Chat.errorEmptyResponse)
        }

        let sessions = AISessionStore.shared
        let providers = AIProviderStore.shared
        let session = resolveSession(request: request, store: sessions)
        // CLI 写入共享 Store；仅切 key window（或兜底）的当前会话，不广播到所有窗口面板。
        ActiveWindowAICenter.shared.resolveChat().selectSession(id: session.id)

        let wantsVision = request.files.contains { path in
            AIAttachmentResolver.pendingAttachment(at: path).kind == .image
        }
        let pair: (AIProviderConfig, AIModelConfig)? = {
            if let modelID = request.model?.trimmingCharacters(in: .whitespacesAndNewlines),
               !modelID.isEmpty {
                return providers.findModel(modelID: modelID)
            }
            if wantsVision, let vision = providers.resolvedModel(for: .vision) {
                return vision
            }
            return providers.resolvedModel(for: .global)
        }()

        guard let pair else {
            return .error(id: request.id, message: L10n.AI.Chat.errorNoProvider)
        }
        let provider = pair.0
        let model = pair.1
        let apiKey = providers.apiKey(for: provider.id)
        let supportsVision = model.capabilities.contains(.vision)

        let pending = request.files.map { AIAttachmentResolver.pendingAttachment(at: ($0 as NSString).standardizingPath) }
        let resolved = AIAttachmentResolver.resolve(attachments: pending, supportsVision: supportsVision)
        let textBlocks = resolved.compactMap { part -> String? in
            if case .textBlock(let block) = part { return block }
            return nil
        }
        let images = resolved.compactMap { part -> AIChatImagePayload? in
            if case .image(let image) = part { return image }
            return nil
        }

        var displayPrompt = prompt
        if displayPrompt.isEmpty && !pending.isEmpty {
            displayPrompt = L10n.AI.Chat.defaultAttachmentPrompt
        }
        var userContent = displayPrompt
        if !textBlocks.isEmpty {
            userContent = textBlocks.joined(separator: "\n\n---\n\n") + "\n\n" + userContent
        }

        let userMessage = AIChatMessage(
            role: .user,
            content: userContent,
            attachmentNames: pending.map(\.displayName),
            displayPrompt: displayPrompt
        )
        sessions.appendMessage(userMessage, to: session.id)

        let assistantID = UUID()
        sessions.appendMessage(
            AIChatMessage(
                id: assistantID,
                role: .assistant,
                content: "",
                modelID: model.modelID,
                providerID: provider.id
            ),
            to: session.id
        )

        var history = (sessions.session(id: session.id)?.messages ?? [])
            .filter { $0.id != assistantID }
            .map { $0.asRequestMessage() }
        if !images.isEmpty, let last = history.indices.last, history[last].role == .user {
            history[last].images = images
        }

        let buffer = StreamTextBuffer()
        do {
            try await AIChatService.streamCompletion(
                provider: provider,
                model: model,
                apiKey: apiKey,
                messages: history
            ) { delta in
                let snapshot = buffer.append(delta)
                if !delta.content.isEmpty {
                    onDelta(delta.content)
                }
                Task { @MainActor in
                    let display = AIThinkingExtractor.answerOnly(snapshot)
                    let shouldPersist = display.count < 32 || display.count % 80 == 0
                    sessions.updateMessage(
                        id: assistantID,
                        in: session.id,
                        content: display,
                        persistToDisk: shouldPersist
                    )
                }
            }
            var finalText = AIThinkingExtractor.answerOnly(buffer.snapshot())
            if finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                finalText = L10n.AI.Chat.errorEmptyResponse
            }
            sessions.updateMessage(id: assistantID, in: session.id, content: finalText, persistToDisk: true)
            return .done(id: request.id, reply: finalText, sessionId: session.id.uuidString)
        } catch is CancellationError {
            return .error(id: request.id, message: L10n.AI.Chat.errorCancelled)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if buffer.snapshot().isEmpty {
                sessions.updateMessage(id: assistantID, in: session.id, content: message)
            }
            return .error(id: request.id, message: message)
        }
    }

    private static func resolveSession(
        request: AISocketAIRequest,
        store: AISessionStore
    ) -> AIChatSession {
        let tag = request.sourceTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "cli"
            : request.sourceTag
        let name = request.session?.trimmingCharacters(in: .whitespacesAndNewlines)

        if request.newSession {
            let title = (name?.isEmpty == false) ? name! : ""
            return store.createSession(title: title, sourceTag: tag)
        }

        if let name, !name.isEmpty {
            if let existing = store.sessions.first(where: { $0.title == name }) {
                return existing
            }
            return store.createSession(title: name, sourceTag: tag)
        }

        if let existing = store.sessions.first(where: { $0.title == "default" && $0.sourceTag.hasPrefix("cli") }) {
            return existing
        }
        return store.createSession(title: "default", sourceTag: tag)
    }
}

/// 线程安全的流式文本缓冲（供 Sendable 回调累积）。
private final class StreamTextBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    func append(_ delta: AIStreamDelta) -> String {
        lock.lock()
        defer { lock.unlock() }
        // CLI 回传以正文为主；思考过程不写入会话落盘。
        if !delta.content.isEmpty {
            text += delta.content
        }
        return text
    }

    func snapshot() -> String {
        lock.lock()
        defer { lock.unlock() }
        return text
    }
}

extension AIProviderStore {
    func findModel(modelID: String) -> (AIProviderConfig, AIModelConfig)? {
        let needle = modelID.lowercased()
        for provider in providers where provider.enabled {
            if let model = provider.models.first(where: {
                $0.modelID.lowercased() == needle || $0.displayName.lowercased() == needle
            }) {
                return (provider, model)
            }
        }
        return nil
    }
}
