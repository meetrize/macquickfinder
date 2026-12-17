import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// AI 可停靠面板：多轮对话 + 流式回复 + 文件引用 chip。
struct AIPanelView: View {
    @Binding var showAI: Bool
    var chromeDensity: DockPanelChromeDensity = .full
    var cwd: String = ""
    var selectedPaths: [String] = []

    @ObservedObject private var chat = AIChatController.shared
    @ObservedObject private var sessions = AISessionStore.shared
    @State private var isDropTargeted = false
    @State private var showHistory = false
    @State private var showSessionPicker = false
    @State private var showModePicker = false
    @State private var showModelPicker = false
    @State private var actionsByMessageID: [UUID: [AIFileActionSuggestion]] = [:]
    @State private var copiedMessageID: UUID?
    @State private var composerHeight: CGFloat = AIChatComposerMetrics.minHeight
    @State private var composerFocusToken: UInt = 0

    var body: some View {
        VStack(spacing: 0) {
            if chromeDensity.showsKindTitle || chromeDensity.showsCollapseAndClose {
                topBar
                Divider()
            }
            sessionToolbar
            Divider()
            messageList
            if let suggestion = chat.modeSuggestion {
                modeSuggestionBanner(suggestion)
            }
            if let warningMessage = chat.warningMessage {
                Text(warningMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }
            if let errorMessage = chat.errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }
            Divider()
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            sessions.reloadFromDisk()
            chat.ensureSession()
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let toastMessage = chat.toastMessage {
                aiToastBanner(toastMessage)
                    .padding(.horizontal, 16)
                    .padding(.bottom, composerHeight + 56)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chat.toastMessage)
        .sheet(isPresented: $showHistory) {
            AIHistorySheet(chat: chat, sessions: sessions, isPresented: $showHistory)
        }
    }

    private func aiToastBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.system(size: 14, weight: .semibold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                chat.dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L10n.Action.cancel)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 420, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    // MARK: - Chrome

    private var topBar: some View {
        HStack(spacing: 8) {
            if chromeDensity.showsKindTitle {
                Label(L10n.Dock.Panel.ai, systemImage: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 0)
            if chromeDensity.showsCollapseAndClose {
                Button {
                    showAI = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: OutputPanelMetrics.titleBarIconWidth, height: OutputPanelMetrics.titleBarHeight)
                }
                .buttonStyle(.plain)
                .help(L10n.Dock.Trailing.closeTab)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var sessionToolbar: some View {
        HStack(spacing: 8) {
            Button {
                chat.newSession()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .help(L10n.AI.Chat.newSession)

            Button {
                showSessionPicker.toggle()
            } label: {
                HStack(spacing: 4) {
                    if chat.activeSession?.pinned == true {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                    }
                    Text(chat.activeSession?.displayTitle ?? L10n.AI.Chat.newSession)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showSessionPicker, arrowEdge: .bottom) {
                AISessionPickerPopover(
                    chat: chat,
                    sessions: sessions,
                    isPresented: $showSessionPicker,
                    onRename: { promptRenameActiveSession() },
                    onOpenHistory: { showHistory = true }
                )
            }

            Spacer(minLength: 0)

            Button {
                showHistory = true
            } label: {
                Image(systemName: "clock")
            }
            .buttonStyle(.borderless)
            .help(L10n.AI.History.open)

            Button {
                chat.deleteActiveSession()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(chat.activeSessionID == nil || chat.isStreaming)
            .help(L10n.AI.Chat.deleteSession)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    private func saveScriptAsSnippet(_ block: AIExtractedScriptBlock, index: Int) {
        SnippetStore.shared.ensureLoaded()
        let draft = SnippetRecordingDraft(
            suggestedName: L10n.AI.Snippet.defaultName(index + 1),
            suggestedScope: .anytime,
            content: block.code
        )
        SnippetEditorWindowController.present(
            snippet: nil,
            draft: draft,
            parentWindow: NSApp.keyWindow,
            onSave: { snippet in
                var saved = snippet
                saved.scriptType = block.scriptType
                SnippetStore.shared.add(saved)
            }
        )
    }

    private func promptRenameActiveSession() {
        guard let session = chat.activeSession else { return }
        let alert = NSAlert()
        alert.messageText = L10n.AI.History.rename
        alert.informativeText = L10n.AI.History.renamePrompt
        alert.addButton(withTitle: L10n.Action.save)
        alert.addButton(withTitle: L10n.Action.cancel)
        let field = KeyEquivalentTextFields.plain(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = session.title.isEmpty ? session.displayTitle : session.title
        alert.accessoryView = field
        DispatchQueue.main.async {
            alert.window.makeFirstResponder(field)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        chat.renameActiveSession(title: title)
    }

    // MARK: - Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if chat.activeMessages.isEmpty {
                        emptyState
                            .padding(.top, 24)
                    } else {
                        ForEach(chat.activeMessages) { message in
                            messageBubble(message)
                                .id(message.id)
                        }
                    }
                }
                .padding(12)
            }
            .onChange(of: chat.activeMessages.last?.content) { _ in
                if let lastID = chat.activeMessages.last?.id {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: chat.activeSessionID) { _ in
                if let lastID = chat.activeMessages.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
            Text(L10n.AI.Panel.placeholderTitle)
                .font(.system(size: 13, weight: .semibold))
            Text(L10n.AI.Chat.emptyHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func messageBubble(_ message: AIChatMessage) -> some View {
        let isUser = message.role == .user
        let isStreamingAssistant = !isUser && chat.streamingAssistantID == message.id
        HStack {
            if isUser { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 4) {
                Text(isUser ? L10n.AI.Chat.roleUser : L10n.AI.Chat.roleAssistant)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                if let names = message.attachmentNames, !names.isEmpty {
                    Text(L10n.AI.Attachment.attachedList(names.joined(separator: ", ")))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Group {
                    if isUser {
                        Text(message.content)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                    } else if message.content.isEmpty, isStreamingAssistant {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        AIMarkdownView(markdown: message.content)
                    }
                }

                if !isUser, !isStreamingAssistant {
                    let parsed = actionsByMessageID[message.id]
                        ?? AIActionParser.parseSuggestions(from: message.content)
                    if !parsed.isEmpty {
                        AISuggestedActionsView(
                            suggestions: Binding(
                                get: { actionsByMessageID[message.id] ?? parsed },
                                set: { actionsByMessageID[message.id] = $0 }
                            ),
                            cwd: cwd
                        )
                        .onAppear {
                            if actionsByMessageID[message.id] == nil {
                                actionsByMessageID[message.id] = parsed
                            }
                        }
                    }

                    let scripts = AIScriptBlockExtractor.extract(from: message.content)
                    if !scripts.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(scripts.enumerated()), id: \.element.id) { index, block in
                                Button {
                                    saveScriptAsSnippet(block, index: index)
                                } label: {
                                    Label(
                                        L10n.AI.Snippet.saveBlock(index + 1, block.language),
                                        systemImage: "square.and.arrow.down"
                                    )
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                if !message.content.isEmpty, !isStreamingAssistant {
                    messageCopyRawButton(message)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isUser ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
            )
            if !isUser { Spacer(minLength: 24) }
        }
    }

    private func messageCopyRawButton(_ message: AIChatMessage) -> some View {
        let justCopied = copiedMessageID == message.id
        return Button {
            copyMessageRaw(message)
        } label: {
            Label(
                justCopied ? L10n.AI.Chat.copiedRaw : L10n.AI.Chat.copyRaw,
                systemImage: justCopied ? "checkmark" : "doc.on.doc"
            )
            .font(.system(size: 10, weight: .medium))
        }
        .buttonStyle(.borderless)
        .controlSize(.mini)
        .foregroundStyle(justCopied ? Color.green : Color.secondary)
        .help(L10n.AI.Chat.copyRawHelp)
        .padding(.top, 2)
    }

    private func copyMessageRaw(_ message: AIChatMessage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(message.content, forType: .string)
        copiedMessageID = message.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if copiedMessageID == message.id {
                copiedMessageID = nil
            }
        }
    }

    // MARK: - Composer

    private var slashMatches: [AISlashCommand] {
        AISlashCommand.matching(prefix: chat.draft)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !chat.pendingAttachments.isEmpty {
                attachmentChips
            }

            if chat.draft.hasPrefix("/"), !slashMatches.isEmpty {
                slashCommandMenu
            }

            AIChatComposerField(
                text: $chat.draft,
                minHeight: AIChatComposerMetrics.minHeight,
                maxHeight: AIChatComposerMetrics.maxHeight,
                focusToken: composerFocusToken,
                onHeightChange: { composerHeight = $0 },
                onSubmit: {
                    chat.sendDraft(cwd: cwd, selectedPaths: selectedPaths)
                }
            )
            .frame(height: composerHeight)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12))
            )

            HStack(spacing: 6) {
                modePickerMenu
                modelPickerButton

                Text(L10n.AI.Chat.inputHint)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if chat.isStreaming {
                    Button(L10n.AI.Chat.stop) {
                        chat.stopStreaming()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                Button {
                    chat.sendDraft(cwd: cwd, selectedPaths: selectedPaths)
                } label: {
                    Label(L10n.AI.Chat.send, systemImage: "paperplane.fill")
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!chat.canSend)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var modePickerMenu: some View {
        Button {
            showModePicker.toggle()
        } label: {
            composerChipLabel(
                title: chat.chatMode.title,
                systemImage: chat.chatMode.systemImage
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(chat.chatMode.subtitle)
        .popover(isPresented: $showModePicker, arrowEdge: .top) {
            AIModePickerPopover(chat: chat, isPresented: $showModePicker)
        }
    }

    private var modelPickerButton: some View {
        Button {
            showModelPicker.toggle()
        } label: {
            composerChipLabel(
                title: chat.modelLabel,
                systemImage: nil
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .help(chat.modelSubtitleLabel.isEmpty ? chat.modelLabel : "\(chat.modelLabel) · \(chat.modelSubtitleLabel)")
        .popover(isPresented: $showModelPicker, arrowEdge: .top) {
            AIModelPickerPopover(chat: chat, isPresented: $showModelPicker)
        }
    }

    private func composerChipLabel(title: String, systemImage: String?) -> some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .contentShape(Capsule())
    }

    private func modeSuggestionBanner(_ suggestion: AIModeSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.AI.Mode.suggestTitle(suggestion.recommended.title))
                        .font(.system(size: 12, weight: .semibold))
                    Text(suggestion.reason)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    chat.clearModeSuggestion()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help(L10n.Action.cancel)
            }
            HStack(spacing: 8) {
                Button(L10n.AI.Mode.switchAndSend) {
                    chat.acceptModeSuggestionAndSend()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(L10n.AI.Mode.keepAndSend) {
                    chat.dismissModeSuggestionAndSend()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(L10n.AI.Mode.allowAutoSwitch) {
                    chat.enableAutoSwitchAndAcceptSuggestion()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.AI.Mode.allowAutoSwitchHelp)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08))
    }

    private var slashCommandMenu: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(slashMatches) { command in
                    Button {
                        chat.draft = command.token + " "
                        composerFocusToken &+= 1
                    } label: {
                        Text(command.token)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                        + Text("  \(command.title)")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(command.title)
                }
            }
        }
    }

    private var attachmentChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chat.pendingAttachments) { attachment in
                    HStack(spacing: 4) {
                        Image(systemName: iconName(for: attachment.kind))
                            .font(.system(size: 10))
                        Text(attachment.displayName)
                            .font(.system(size: 11))
                            .lineLimit(1)
                        Button {
                            chat.removeAttachment(id: attachment.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                }
            }
        }
    }

    private func iconName(for kind: AIAttachmentKind) -> String {
        switch kind {
        case .directory: return "folder"
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .spreadsheet: return "tablecells"
        case .text: return "doc.text"
        case .binary: return "doc"
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        chat.addAttachments(paths: [url.path])
                    }
                }
            }
        }
        return handled
    }
}

