import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// AI 可停靠面板：多轮对话 + 流式回复 + 文件引用 chip。
struct AIPanelView: View {
    @Binding var showAI: Bool
    var chromeDensity: DockPanelChromeDensity = .full
    /// 堆叠态折叠；标签宿主不展示折叠控件。
    @Binding var isContentCollapsed: Bool
    /// 铺满主内容区（遮挡文件列表）；底部停靠区仍可见。
    @Binding var isFullscreen: Bool
    var cwd: String = ""
    var selectedPaths: [String] = []
    /// 本窗布局 ID，用于 AI 进程归属与管理器过滤。
    var ownerLayoutID: UUID = UUID()

    @EnvironmentObject private var chat: AIChatController
    @ObservedObject private var sessions = AISessionStore.shared
    @ObservedObject private var jobStore = JobStore.shared
    @State private var isDropTargeted = false
    @State private var showHistory = false
    @State private var showSessionPicker = false
    @State private var showModePicker = false
    @State private var showModelPicker = false
    @State private var showProcessManager = false
    @State private var processManagerHighlightJobID: UUID?
    @State private var copiedMessageID: UUID?
    @State private var composerHeight: CGFloat = AIChatComposerMetrics.minHeight
    @State private var composerFocusToken: UInt = 0
    /// 递增后强制消息列表滚到最新。
    @State private var scrollBottomTrigger: UInt = 0
    /// 贴底跟随：用户上滚后暂停自动滚底，滚回底部后恢复。
    @State private var scrollPin = AIChatScrollPinModel()
    /// 技能推荐多候选时，用户当前选中的 skill id。
    @State private var selectedSkillPickID: String?
    /// 技能推荐列表当前页（0 起）。
    @State private var skillSuggestionPage: Int = 0
    /// 技能 chip / 推荐卡片：悬停简介浮动层（skill id）。
    @State private var hoveredSkillInfoID: String?
    @State private var dismissSkillInfoHoverTask: Task<Void, Never>?
    @AppStorage(AppPreferences.AI.guidanceSidebarForceVisible)
    private var guidanceSidebarForceVisible: Bool = false

    private var activeAIProcessCount: Int {
        jobStore.activeAIJobCount(ownerLayoutID: ownerLayoutID)
    }

    /// 右侧堆叠：顶栏与 Preview/Snippets 同高，会话按钮并入标题栏。
    private var isStackChrome: Bool { chromeDensity == .full }

    private var isEffectivelyCollapsed: Bool {
        isStackChrome && chromeDensity.showsCollapseAndClose && isContentCollapsed
    }

    var body: some View {
        VStack(spacing: 0) {
            if isStackChrome {
                stackTopBar
                Divider()
            } else {
                if chromeDensity.showsKindTitle || chromeDensity.showsCollapseAndClose {
                    embeddedTopBar
                    Divider()
                }
                sessionToolbar
                Divider()
            }
            if !isEffectivelyCollapsed {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        messageList
                        if let suggestion = chat.modeSuggestion {
                            modeSuggestionBanner(suggestion)
                        }
                        if chat.isMatchingSkills {
                            skillMatchingBanner
                        }
                        if let skillSuggestion = chat.skillSuggestion {
                            skillSuggestionBanner(skillSuggestion)
                                .onAppear {
                                    resetSkillSuggestionPaging(for: skillSuggestion)
                                }
                                .onChange(of: skillSuggestion.promptSnapshot) { _ in
                                    resetSkillSuggestionPaging(for: skillSuggestion)
                                }
                        }
                        if let deepSuggestion = chat.deepResearchSuggestion {
                            deepResearchSuggestionBanner(deepSuggestion)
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

                    // 流程 / 任务验收：统一右侧可折叠侧栏（不再挤在输入框上方）。
                    AIGuidanceSidebar(cwd: cwd, selectedPaths: selectedPaths)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .textBackgroundColor))
        // 气泡 `.textSelection` / 输入框为第一响应者时，拦截 ⌘A/C/V/X/Z，避免被文件剪贴板 Command 吃掉。
        .background(TextInputEditingKeyMonitor())
        .onAppear {
            sessions.reloadFromDisk()
            chat.ensureSession()
            // 历史建议不再自动执行；进行中的流式助手消息会被跳过，避免毒化本轮自动应用资格。
            chat.abandonHistoricalActionAutoApply()
            // 触发 messageList 在布局后贴底（见 scrollBottomTrigger）。
            scrollBottomTrigger &+= 1
        }
        .onChange(of: showAI) { visible in
            if visible {
                scrollBottomTrigger &+= 1
            }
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
        .sheet(isPresented: $showProcessManager) {
            AIProcessManagerView(
                ownerLayoutID: ownerLayoutID,
                initialHighlightJobID: processManagerHighlightJobID,
                onDismiss: {
                    showProcessManager = false
                    processManagerHighlightJobID = nil
                },
                onJumpToMessage: { sessionID, messageID in
                    chat.selectSession(id: sessionID)
                    chat.scrollToMessageID = messageID
                }
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .aiProcessManagerOpen)) { note in
            if let layoutID = note.userInfo?["ownerLayoutID"] as? UUID, layoutID != ownerLayoutID {
                return
            }
            processManagerHighlightJobID = note.userInfo?["highlightJobID"] as? UUID
            showProcessManager = true
        }
    }

    @ViewBuilder
    private func guidanceSidebarToolbarButton(compact: Bool) -> some View {
        let systemName = guidanceSidebarForceVisible
            ? "sidebar.right"
            : "rectangle.split.2x1"
        let help = guidanceSidebarForceVisible
            ? L10n.AI.GuidanceSidebar.toolbarToggleHide
            : L10n.AI.GuidanceSidebar.toolbarToggleShow
        if compact {
            stackChromeIconButton(systemName: systemName, help: help) {
                toggleGuidanceSidebar()
            }
        } else {
            Button {
                toggleGuidanceSidebar()
            } label: {
                Image(systemName: systemName)
            }
            .buttonStyle(.borderless)
            .help(help)
            .accessibilityLabel(L10n.AI.GuidanceSidebar.toolbarToggle)
        }
    }

    private func toggleGuidanceSidebar() {
        if guidanceSidebarForceVisible {
            guidanceSidebarForceVisible = false
        } else {
            guidanceSidebarForceVisible = true
            UserDefaults.standard.set(false, forKey: AppPreferences.AI.guidanceSidebarCollapsed)
        }
    }

    private func processManagerToolbarButton(compact: Bool) -> some View {
        let iconWidth = compact ? RightPanelChromeMetrics.iconButtonWidth : 22
        let iconHeight = compact ? PanelTopBarMetrics.contentHeight : 22
        // 顶栏 `.clipped()` 会裁掉出界 offset；把角标画在加宽后的框内右上角。
        let showsBadge = activeAIProcessCount > 0
        let badgeExtra: CGFloat = showsBadge ? 8 : 0
        return Button {
            processManagerHighlightJobID = nil
            showProcessManager = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: compact ? 12 : 13, weight: .regular))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsBadge {
                    Text(activeAIProcessCount > 9 ? "9+" : "\(activeAIProcessCount)")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange))
                        .padding(.top, 2)
                        .padding(.trailing, 1)
                }
            }
            .frame(width: iconWidth + badgeExtra, height: iconHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(L10n.AI.Processes.openHelp)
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

    /// 堆叠：与 Preview/Snippets 同高的单行顶栏（会话操作并入）。
    private var stackTopBar: some View {
        HStack(spacing: RightPanelChromeMetrics.spacing) {
            if chromeDensity.showsCollapseAndClose {
                stackChromeIconButton(
                    systemName: isContentCollapsed ? "chevron.up" : "chevron.down",
                    help: isContentCollapsed ? L10n.AI.Panel.expand : L10n.AI.Panel.collapse
                ) {
                    isContentCollapsed.toggle()
                }
                .layoutPriority(8)
            }

            if chromeDensity.showsKindTitle {
                Label(L10n.Dock.Panel.ai, systemImage: "sparkles")
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .labelStyle(.titleAndIcon)
                    .layoutPriority(0)
            }

            if !isEffectivelyCollapsed {
                sessionPickerButton(compact: true)
                    .layoutPriority(2)

                Spacer(minLength: 0)

                stackChromeIconButton(systemName: "plus", help: L10n.AI.Chat.newSession) {
                    chat.newSession()
                }
                stackChromeIconButton(systemName: "clock", help: L10n.AI.History.open) {
                    showHistory = true
                }
                guidanceSidebarToolbarButton(compact: true)
                processManagerToolbarButton(compact: true)
                stackChromeIconButton(
                    systemName: "trash",
                    help: L10n.AI.Chat.deleteSession,
                    disabled: chat.activeSessionID == nil || chat.isStreaming
                ) {
                    chat.deleteActiveSession()
                }
                stackChromeIconButton(systemName: "gearshape", help: L10n.AI.Panel.openSettings) {
                    openAISettings()
                }
            } else {
                Spacer(minLength: 0)
            }

            // 紧挨关闭键并提高优先级，窄栏时不被会话标题/其它图标挤掉。
            fullscreenToolbarButton(compact: true)
                .layoutPriority(9)

            if chromeDensity.showsCollapseAndClose {
                stackChromeIconButton(systemName: "xmark", help: L10n.Dock.Trailing.closeTab) {
                    showAI = false
                }
                .layoutPriority(10)
            }
        }
        .frame(height: PanelTopBarMetrics.contentHeight)
        .frame(maxWidth: .infinity)
        .clipped()
        .padding(.horizontal, RightPanelChromeMetrics.horizontalPadding)
        .padding(.vertical, PanelTopBarMetrics.verticalPadding)
    }

    private func stackChromeIconButton(
        systemName: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
        }
        .buttonStyle(.borderless)
        .frame(
            width: RightPanelChromeMetrics.iconButtonWidth,
            height: PanelTopBarMetrics.contentHeight
        )
        .contentShape(Rectangle())
        .disabled(disabled)
        .help(help)
    }

    /// 标签/底栏嵌入：矮顶栏（标题、设置、关闭）。
    private var embeddedTopBar: some View {
        HStack(spacing: 8) {
            if chromeDensity.showsKindTitle {
                Label(L10n.Dock.Panel.ai, systemImage: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 0)
            Button {
                openAISettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(
                        width: OutputPanelMetrics.titleBarIconWidth,
                        height: OutputPanelMetrics.titleBarHeight
                    )
            }
            .buttonStyle(.plain)
            .help(L10n.AI.Panel.openSettings)
            if chromeDensity.showsCollapseAndClose {
                Button {
                    showAI = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(
                            width: OutputPanelMetrics.titleBarIconWidth,
                            height: OutputPanelMetrics.titleBarHeight
                        )
                }
                .buttonStyle(.plain)
                .help(L10n.Dock.Trailing.closeTab)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private func fullscreenToolbarButton(compact: Bool) -> some View {
        let systemName = isFullscreen
            ? "arrow.down.right.and.arrow.up.left"
            : "arrow.up.left.and.arrow.down.right"
        let help = isFullscreen ? L10n.AI.Panel.exitFullscreen : L10n.AI.Panel.enterFullscreen
        if compact {
            stackChromeIconButton(systemName: systemName, help: help) {
                isFullscreen.toggle()
            }
        } else {
            Button {
                isFullscreen.toggle()
            } label: {
                Image(systemName: systemName)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(
                        width: OutputPanelMetrics.titleBarIconWidth,
                        height: OutputPanelMetrics.titleBarHeight
                    )
            }
            .buttonStyle(.plain)
            .help(help)
        }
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

            sessionPickerButton(compact: false)

            Spacer(minLength: 0)

            Button {
                showHistory = true
            } label: {
                Image(systemName: "clock")
            }
            .buttonStyle(.borderless)
            .help(L10n.AI.History.open)

            guidanceSidebarToolbarButton(compact: false)

            processManagerToolbarButton(compact: false)

            Button {
                chat.deleteActiveSession()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(chat.activeSessionID == nil || chat.isStreaming)
            .help(L10n.AI.Chat.deleteSession)

            Button {
                openAISettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help(L10n.AI.Panel.openSettings)

            // tabs / 底栏嵌入无独立顶栏时，全屏入口挂在会话工具条。
            fullscreenToolbarButton(compact: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    private func sessionPickerButton(compact: Bool) -> some View {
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
            .frame(maxWidth: compact ? 140 : .infinity, alignment: .leading)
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

    private static let scrollBottomID = "ai-scroll-bottom"

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // 必须用 VStack：切到「预览」再回来会重建本视图；LazyVStack 对未布局行估高不准，
                // 再 scrollTo 底部时偏移会落在真实内容之外 → 聊天区一片空白（拖动一下才恢复）。
                VStack(alignment: .leading, spacing: 10) {
                    if chat.activeMessages.isEmpty {
                        emptyState
                            .padding(.top, 24)
                    } else {
                        ForEach(chat.activeMessages) { message in
                            Group {
                                if message.hiddenFromUI == true {
                                    EmptyView()
                                } else if message.role == .localAction {
                                    // 已挂到对应助手气泡下则跳过；无关联则降级为独立「本机」泡。
                                    if shouldRenderOrphanLocalAction(message) {
                                        orphanLocalActionBubble(message)
                                    }
                                } else {
                                    messageBubble(message)
                                }
                            }
                            .id(message.id)
                        }
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.scrollBottomID)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AIChatScrollPinObserver(pin: scrollPin))
            }
            .id(chat.activeSessionID)
            .onAppear {
                // 冷启动 / 切回 AI 标签时滚到最新对话。
                scrollToLatest(proxy: proxy, animated: false, remount: true, force: true)
            }
            .onChange(of: scrollBottomTrigger) { _ in
                scrollToLatest(proxy: proxy, animated: false, remount: true, force: true)
            }
            .onChange(of: chat.activeSessionID) { _ in
                scrollPin.resetForSessionChange()
                scrollToLatest(proxy: proxy, animated: false, remount: true, force: true)
            }
            .onChange(of: chat.scrollToMessageID) { targetID in
                guard let targetID else { return }
                scrollPin.pinToBottom = false
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(targetID, anchor: .center)
                }
                chat.scrollToMessageID = nil
            }
            .onChange(of: chat.activeMessages.count) { _ in
                // 用户刚发出消息时强制贴底；其余情况尊重上滚。
                if chat.activeMessages.last?.role == .user {
                    scrollPin.pinToBottom = true
                }
                guard scrollPin.pinToBottom else { return }
                scrollToLatest(proxy: proxy, animated: true, settleLayout: true)
            }
            .onChange(of: chat.activeMessages.last?.content) { _ in
                // 流式输出时仅在贴底时跟随，避免抢用户上滚。
                guard scrollPin.pinToBottom else { return }
                scrollToLatest(proxy: proxy, animated: !chat.isStreaming, settleLayout: chat.isStreaming)
            }
            .onChange(of: chat.streamingReasoningPreview) { _ in
                // 思考过程面板增高不改 message.content，需单独跟随。
                guard scrollPin.pinToBottom else { return }
                scrollToLatest(proxy: proxy, animated: false, settleLayout: true)
            }
            .onChange(of: chat.streamingAssistantID) { _ in
                guard scrollPin.pinToBottom else { return }
                scrollToLatest(proxy: proxy, animated: false, settleLayout: true)
            }
            .onChange(of: chat.isStreaming) { streaming in
                guard scrollPin.pinToBottom else { return }
                // 开始/结束流式都会改底部高度（等待态、思考态、建议卡片）。
                scrollToLatest(proxy: proxy, animated: !streaming, settleLayout: true)
            }
        }
    }

    private func scrollToLatest(
        proxy: ScrollViewProxy,
        animated: Bool,
        remount: Bool = false,
        force: Bool = false,
        settleLayout: Bool = false
    ) {
        guard !chat.activeMessages.isEmpty else { return }
        if force {
            scrollPin.pinToBottom = true
        }
        let pin = scrollPin
        // 等布局完成后再滚；切回标签时多等一帧，避免贴底滚到空白区。
        // 每帧重读 pinToBottom：用户上滚后立刻停止后续贴底，避免与流式抢滚动。
        DispatchQueue.main.async {
            guard force || pin.pinToBottom else { return }
            let scroll = {
                proxy.scrollTo(Self.scrollBottomID, anchor: .bottom)
            }
            if animated {
                withAnimation(.easeOut(duration: 0.15), scroll)
            } else {
                scroll()
            }
            DispatchQueue.main.async {
                guard force || pin.pinToBottom else { return }
                proxy.scrollTo(Self.scrollBottomID, anchor: .bottom)
            }
            if remount {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    guard force || pin.pinToBottom else { return }
                    proxy.scrollTo(Self.scrollBottomID, anchor: .bottom)
                }
            }
            if settleLayout {
                // 思考 DisclosureGroup / 流式卡片异步增高后再贴一次。
                pin.scheduleSettleScroll {
                    guard force || pin.pinToBottom else { return }
                    proxy.scrollTo(Self.scrollBottomID, anchor: .bottom)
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

    private func shouldRenderOrphanLocalAction(_ message: AIChatMessage) -> Bool {
        guard message.role == .localAction else { return false }
        guard let related = message.relatedAssistantMessageID else { return true }
        return !chat.activeMessages.contains { $0.id == related && $0.role == .assistant }
    }

    private func localActionResults(forAssistantID id: UUID) -> [AIChatMessage] {
        chat.activeMessages.filter {
            $0.role == .localAction && $0.relatedAssistantMessageID == id
        }
    }

    @ViewBuilder
    private func orphanLocalActionBubble(_ message: AIChatMessage) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.AI.Chat.roleLocal)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                AILocalActionResultView(
                    message: message,
                    cwd: cwd,
                    selectedPaths: selectedPaths,
                    ownerLayoutID: ownerLayoutID
                )
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            Spacer(minLength: 24)
        }
    }

    @ViewBuilder
    private func messageBubble(_ message: AIChatMessage) -> some View {
        let isUser = message.role == .user
        let isAssistant = message.role == .assistant
        let isStreamingAssistant = isAssistant && chat.streamingAssistantID == message.id
        HStack {
            if isUser { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 6) {
                Text(isUser ? L10n.AI.Chat.roleUser : L10n.AI.Chat.roleAssistant)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                if isUser {
                    userMessageMetaChips(message)
                }

                if let names = message.attachmentNames, !names.isEmpty {
                    Text(L10n.AI.Attachment.attachedList(names.joined(separator: ", ")))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Group {
                    if isUser {
                        Text(message.visiblePrompt)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                        if message.showsInjectedContextDisclosure {
                            userInjectedContextDisclosure(message)
                        }
                    } else if isAssistant {
                        assistantMessageBody(
                            message: message,
                            isStreamingAssistant: isStreamingAssistant
                        )
                    }
                }

                if isAssistant, isStreamingAssistant, let status = chat.webResearchStatus, !status.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text(status)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                if isAssistant {
                    let paths = chat.webPathByAssistantID[message.id] ?? []
                    let sources = chat.webSourcesByAssistantID[message.id] ?? []
                    if !paths.isEmpty || !sources.isEmpty {
                        webResearchEvidenceBlock(paths: paths, sources: sources)
                    }
                }

                if isAssistant, let packet = chat.deepPacketsByAssistantID[message.id] {
                    AIDeepResearchResultView(packet: packet) {
                        chat.continueWithDeepAnswer(packet, cwd: cwd, selectedPaths: selectedPaths)
                    }
                }

                if isAssistant, !isStreamingAssistant {
                    let parsed = AIActionParser.parseSuggestions(from: message.content)
                    if !parsed.isEmpty {
                        let suggestions = chat.ensureActionSuggestions(
                            for: message.id,
                            parsed: parsed
                        )
                        AISuggestedActionsView(
                            messageID: message.id,
                            suggestions: Binding(
                                get: {
                                    chat.actionSuggestions(for: message.id) ?? suggestions
                                },
                                set: { chat.setActionSuggestions($0, for: message.id) }
                            ),
                            cwd: cwd
                        )
                    }

                    ForEach(localActionResults(forAssistantID: message.id)) { local in
                        AILocalActionResultView(
                            message: local,
                            cwd: cwd,
                            selectedPaths: selectedPaths,
                            ownerLayoutID: ownerLayoutID
                        )
                    }
                }

                if !message.content.isEmpty, !isStreamingAssistant, isUser || isAssistant {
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

    @ViewBuilder
    private func assistantMessageBody(
        message: AIChatMessage,
        isStreamingAssistant: Bool
    ) -> some View {
        let reasoning = isStreamingAssistant ? chat.streamingReasoningPreview : ""

        VStack(alignment: .leading, spacing: 8) {
            if !reasoning.isEmpty {
                AIThinkingPreviewView(
                    text: reasoning,
                    isLive: isStreamingAssistant && message.content.isEmpty,
                    startedAt: isStreamingAssistant ? chat.streamStartedAt : nil
                )
            }

            if message.content.isEmpty {
                if isStreamingAssistant, reasoning.isEmpty {
                    AIStreamingWaitingView(startedAt: chat.streamStartedAt)
                }
            } else {
                // 流式与定稿统一走分段渲染；actions / tools 走友好卡片，避免裸 JSON。
                let display = AIActionDSMLNormalizer.normalize(message.content)
                let needsStructuredCards = display.contains("```meofind-actions")
                    || display.contains("```meofind-tools")
                    || display.contains("\"web_search\"")
                    || display.contains("\"web_fetch\"")
                    || display.contains("\"deep_research\"")
                    || display.contains("\"query\"")
                    || display.contains("\"op\"")
                    || !MeoFindToolsParser.extractCalls(from: display).isEmpty
                    || !AIActionParser.parseSuggestions(from: display).isEmpty
                if needsStructuredCards || isStreamingAssistant {
                    AIStreamingAssistantContentView(
                        content: display,
                        isStreaming: isStreamingAssistant
                    )
                } else {
                    AIMarkdownView(markdown: display)
                }
            }
        }
    }

    @ViewBuilder
    private func userMessageMetaChips(_ message: AIChatMessage) -> some View {
        if let meta = message.contextMeta {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    userMetaChipViews(meta)
                }
                VStack(alignment: .leading, spacing: 4) {
                    userMetaChipViews(meta)
                }
            }
        }
    }

    @ViewBuilder
    private func userMetaChipViews(_ meta: AIMessageContextMeta) -> some View {
        if !meta.cwd.isEmpty {
            metaChip(
                title: L10n.AI.Chat.metaCWD((meta.cwd as NSString).lastPathComponent),
                systemImage: "folder",
                help: meta.cwd
            )
        }
        if !meta.modeTitle.isEmpty {
            metaChip(
                title: L10n.AI.Chat.metaMode(meta.modeTitle),
                systemImage: "bubble.left.and.bubble.right"
            )
        }
        let selected = meta.selectedSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !selected.isEmpty, selected != L10n.AI.Chat.workspaceNoSelection {
            metaChip(
                title: L10n.AI.Chat.metaSelected(selected),
                systemImage: "checkmark.circle"
            )
        }
    }

    private func metaChip(title: String, systemImage: String, help: String? = nil) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.system(size: 9, weight: .semibold))
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .foregroundStyle(.secondary)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .help(help ?? title)
    }

    private func userInjectedContextDisclosure(_ message: AIChatMessage) -> some View {
        DisclosureGroup {
            Text(message.content)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            Text(L10n.AI.Chat.sendContext)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.top, 2)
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

            if !chat.pendingSkillIDs.isEmpty {
                pendingSkillChips
            }

            if chat.draft.hasPrefix("/"), !slashMatches.isEmpty {
                slashCommandMenu
            }

            HStack(alignment: .bottom, spacing: 6) {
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

                composerSendButton
                    .padding(.bottom, 2)
            }
            .padding(.leading, 6)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12))
            )
            .onChange(of: chat.draft) { draft in
                // 发送清空后强制收回单行高度（不依赖 Representable 在 update 期间写 State）。
                if draft.isEmpty {
                    composerHeight = AIChatComposerMetrics.minHeight
                }
            }

            HStack(spacing: 6) {
                modePickerMenu
                modelPickerButton
                webResearchModeMenu
                skillIntentMatchToggle

                Text(L10n.AI.Chat.inputHint)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var webResearchModeMenu: some View {
        Menu {
            ForEach(WebResearchMode.allCases) { mode in
                Button {
                    chat.webResearchMode = mode
                } label: {
                    if chat.webResearchMode == mode {
                        Label(mode.title, systemImage: "checkmark")
                    } else {
                        Text(mode.title)
                    }
                }
            }
        } label: {
            composerChipLabel(
                title: webResearchChipTitle,
                systemImage: "globe"
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(chat.webResearch.gate == .off)
        .help(chat.webResearch.gate == .off
              ? L10n.Settings.AI.WebResearch.doctorGateOff
              : webResearchChipTitle)
    }

    private var webResearchChipTitle: String {
        switch chat.webResearch.effectiveMode(chat.webResearchMode) {
        case .off: return L10n.AI.WebResearch.chipOff
        case .light: return L10n.AI.WebResearch.chipLight
        case .deep: return L10n.AI.WebResearch.chipDeep
        }
    }

    @ViewBuilder
    private func webResearchEvidenceBlock(
        paths: [WebResearchPathTrace],
        sources: [AIToolSource]
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !paths.isEmpty {
                webPathBlock(paths)
            }
            if !sources.isEmpty {
                webSourcesBlock(sources)
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func webPathBlock(_ paths: [WebResearchPathTrace]) -> some View {
        // 无标题「检索路径」：直接显示标签流；过宽才换行；多轮用 #n 区分。
        SnippetFlowLayout(horizontalSpacing: 6, verticalSpacing: 5) {
            ForEach(Array(paths.enumerated()), id: \.element.id) { index, trace in
                if index > 0 {
                    webPathRoundSeparator
                }
                webPathRoundTags(
                    trace,
                    roundIndex: index,
                    showRoundIndex: paths.count > 1
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.AI.WebResearch.pathTitle)
    }

    /// 一轮调用的标签组（工具序号 + 级联步骤），作为 FlowLayout 的一个单元。
    @ViewBuilder
    private func webPathRoundTags(
        _ trace: WebResearchPathTrace,
        roundIndex: Int,
        showRoundIndex: Bool
    ) -> some View {
        HStack(spacing: 4) {
            if showRoundIndex {
                Text("#\(roundIndex + 1)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                    .help(webPathToolFullLabel(trace.tool, index: roundIndex))
            }
            ForEach(Array(trace.steps.enumerated()), id: \.offset) { stepIndex, step in
                if stepIndex > 0 || showRoundIndex {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.quaternary)
                }
                webPathStepChip(
                    step,
                    isWinner: step.layer == trace.winner && step.outcome == .success
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(trace.compactSummary)
    }

    private var webPathRoundSeparator: some View {
        Text("·")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.quaternary)
            .padding(.horizontal, 1)
            .accessibilityHidden(true)
    }

    private func webPathToolFullLabel(_ tool: String, index: Int) -> String {
        let name: String
        switch tool {
        case "web_search": name = L10n.AI.WebResearch.pathToolSearch
        case "web_fetch": name = L10n.AI.WebResearch.pathToolFetch
        default: name = tool
        }
        return "\(name) #\(index + 1)"
    }

    @ViewBuilder
    private func webPathStepChip(_ step: WebResearchPathStep, isWinner: Bool) -> some View {
        let tint: Color = {
            switch step.outcome {
            case .success: return .green
            case .failed: return .orange
            case .skipped: return .secondary
            }
        }()
        HStack(spacing: 3) {
            Circle()
                .fill(tint.opacity(step.outcome == .skipped ? 0.35 : 0.9))
                .frame(width: 5, height: 5)
            Text(step.layer.title)
                .font(.system(size: 10, weight: isWinner ? .semibold : .regular))
            if let detail = step.detail, !detail.isEmpty, step.outcome != .skipped {
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(isWinner ? 0.16 : 0.07))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(tint.opacity(isWinner ? 0.45 : 0.16), lineWidth: 0.5)
        )
        .help(step.detail ?? step.layer.title)
    }

    @ViewBuilder
    private func webSourcesBlock(_ sources: [AIToolSource]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.AI.WebResearch.sources)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(sources.prefix(8)) { source in
                Button {
                    if let url = URL(string: source.url) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(alignment: .top, spacing: 4) {
                        Image(systemName: "link")
                            .font(.system(size: 9))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(source.title.isEmpty ? source.url : source.title)
                                .font(.system(size: 11))
                                .lineLimit(1)
                            Text(source.url)
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 发送 / 停止：空内容灰、可发送绿、流式中为暂停环。
    private var composerSendButton: some View {
        let streaming = chat.isStreaming
        let canSend = chat.canSend
        return Button {
            if streaming {
                chat.stopStreaming()
            } else {
                chat.sendDraft(cwd: cwd, selectedPaths: selectedPaths)
            }
        } label: {
            composerSendButtonLabel(streaming: streaming, canSend: canSend)
        }
        .buttonStyle(.plain)
        .disabled(!streaming && !canSend)
        .help(streaming ? L10n.AI.Chat.stop : L10n.AI.Chat.send)
        .accessibilityLabel(streaming ? L10n.AI.Chat.stop : L10n.AI.Chat.send)
        .background(
            Group {
                Button(action: { chat.sendDraft(cwd: cwd, selectedPaths: selectedPaths) }) {
                    EmptyView()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(streaming || !canSend)

                Button(action: { chat.stopStreaming() }) {
                    EmptyView()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(!streaming)
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)
        )
    }

    private func composerSendButtonLabel(streaming: Bool, canSend: Bool) -> some View {
        ZStack {
            if streaming {
                Circle()
                    .fill(AIComposerSendStyle.stopFill)
                Circle()
                    .strokeBorder(AIComposerSendStyle.stopInk, lineWidth: 2.25)
                    .padding(3.5)
                HStack(spacing: 3) {
                    Capsule()
                        .fill(AIComposerSendStyle.stopInk)
                        .frame(width: 2.5, height: 9)
                    Capsule()
                        .fill(AIComposerSendStyle.stopInk)
                        .frame(width: 2.5, height: 9)
                }
            } else {
                Circle()
                    .fill(canSend ? AIComposerSendStyle.sendEnabled : AIComposerSendStyle.sendDisabled)
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 28, height: 28)
        .contentShape(Circle())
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

    /// 模型右侧：勾选后按意图匹配技能；不勾选则为普通对话。
    private var skillIntentMatchToggle: some View {
        let enabled = chat.skills.intentMatchEnabled
        return Button {
            chat.skills.intentMatchEnabled.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(enabled ? Color.accentColor : Color.secondary)
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 10, weight: .semibold))
                Text(L10n.AI.Skills.matchIntent)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(enabled ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(enabled ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(L10n.AI.Skills.matchIntentHelp)
        .accessibilityLabel(L10n.AI.Skills.matchIntent)
        .accessibilityAddTraits(enabled ? [.isSelected] : [])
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

    private var pendingSkillChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chat.pendingSkillIDs, id: \.self) { id in
                    attachedSkillChip(id: id)
                }
            }
        }
    }

    private func attachedSkillManifest(id: String) -> SkillManifest? {
        chat.skills.installed.first { $0.id == id }
            ?? chat.skills.matchableRecords.first { $0.id == id }
    }

    @ViewBuilder
    private func attachedSkillChip(id: String) -> some View {
        let manifest = attachedSkillManifest(id: id)
        let name = manifest?.name ?? id
        let title = manifest?.name ?? id
        let description = manifest?.description.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        HStack(spacing: 4) {
            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 10, weight: .semibold))
            Text(L10n.AI.Skills.attached(name))
                .font(.system(size: 11))
                .lineLimit(1)
            Button {
                chat.removePendingSkill(id: id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
        )
        // 不用 SwiftUI `.popover`：在横向 ScrollView 里锚点会偏、内容区会被撑出大块空白。
        .background(
            SkillAttachedInfoPopoverAnchor(
                isPresented: hoveredSkillInfoID == id,
                title: title,
                descriptionText: description,
                pageURL: manifest?.hubPageURL,
                onHoverChange: { hovering in
                    updateSkillInfoHover(id: id, hovering: hovering)
                }
            )
            .allowsHitTesting(false)
        )
        .onHover { hovering in
            updateSkillInfoHover(id: id, hovering: hovering)
        }
    }

    private func updateSkillInfoHover(id: String, hovering: Bool) {
        dismissSkillInfoHoverTask?.cancel()
        dismissSkillInfoHoverTask = nil
        if hovering {
            hoveredSkillInfoID = id
            return
        }
        // 短暂延迟，便于鼠标移到浮动层内点链接。
        dismissSkillInfoHoverTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            if hoveredSkillInfoID == id {
                hoveredSkillInfoID = nil
            }
        }
    }

    private func skillInfoHoverAnchor(for manifest: SkillManifest) -> some View {
        let description = manifest.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return SkillAttachedInfoPopoverAnchor(
            isPresented: hoveredSkillInfoID == manifest.id,
            title: manifest.name,
            descriptionText: description,
            pageURL: manifest.hubPageURL,
            onHoverChange: { hovering in
                updateSkillInfoHover(id: manifest.id, hovering: hovering)
            }
        )
        .allowsHitTesting(false)
    }

    private var skillMatchingBanner: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(L10n.AI.Skills.matching)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.06))
    }

    private func deepResearchSuggestionBanner(_ suggestion: DeepResearchSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.AI.WebResearch.deepSuggestTitle)
                .font(.system(size: 12, weight: .semibold))
            if !suggestion.reason.isEmpty {
                Text(suggestion.reason)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(L10n.AI.WebResearch.deepSuggestAccept) {
                    chat.acceptDeepResearchSuggestionAndSend()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(L10n.AI.WebResearch.deepSuggestDismiss) {
                    chat.dismissDeepResearchSuggestionAndSend()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(L10n.Action.cancel) {
                    chat.clearDeepResearchSuggestion()
                }
                .buttonStyle(.plain)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08))
    }

    private func resetSkillSuggestionPaging(for suggestion: SkillSuggestion) {
        skillSuggestionPage = 0
        selectedSkillPickID = SkillIntentMatcher.suggestionChoices(from: suggestion.result)
            .first?.manifest.id
    }

    private func skillSuggestionBanner(_ suggestion: SkillSuggestion) -> some View {
        let choices = SkillIntentMatcher.suggestionChoices(from: suggestion.result)
        let paging = SkillIntentMatcher.suggestionPage(choices: choices, page: skillSuggestionPage)
        let pageItems = paging.items
        let pageCount = paging.pageCount
        let currentPage = paging.page
        let selected = choices.first(where: { $0.manifest.id == selectedSkillPickID })
            ?? pageItems.first
            ?? choices.first
        let selectedInstalled = selected.map { $0.manifest.installState != .catalogOnly } ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.blue)
                Text(
                    choices.count > 1
                        ? L10n.AI.Skills.chooseOne
                        : L10n.AI.Skills.suggestTitle(selected?.manifest.name ?? "")
                )
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .layoutPriority(1)
                if choices.count == 1, let only = selected {
                    skillInstallStatusLabel(only.manifest.installState)
                }
                Spacer(minLength: 4)
                if pageCount > 1 {
                    skillSuggestionPager(
                        page: currentPage,
                        pageCount: pageCount,
                        pageItems: pageItems
                    )
                }
                Button {
                    chat.clearSkillSuggestion()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help(L10n.Action.cancel)
            }
            // 单候选：悬停标题区弹出简介（含网页介绍）。
            .background {
                if choices.count == 1, let only = selected {
                    skillInfoHoverAnchor(for: only.manifest)
                }
            }
            .onHover { hovering in
                guard choices.count == 1, let only = selected else { return }
                updateSkillInfoHover(id: only.manifest.id, hovering: hovering)
            }
            .help(suggestion.result.reason)

            if choices.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(pageItems) { hit in
                        skillChoiceRow(hit, isSelected: hit.manifest.id == selected?.manifest.id)
                    }
                }
            }

            HStack(spacing: 8) {
                if let selected, selectedInstalled {
                    Button(L10n.AI.Skills.useAndSend) {
                        chat.acceptSkillSuggestionAndSend(preferredID: selected.manifest.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else if let selected {
                    Button(L10n.AI.Skills.installAndSend) {
                        chat.installCatalogSkillAndSend(id: selected.manifest.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button(L10n.AI.Skills.skipAndSend) {
                    chat.dismissSkillSuggestionAndSend()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if selectedInstalled {
                    Button(L10n.AI.Skills.enableAuto) {
                        chat.enableAutoSkillMatchAndAccept(preferredID: selected?.manifest.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.AI.Skills.enableAutoHelp)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.06))
        .onChange(of: skillSuggestionPage) { newPage in
            let next = SkillIntentMatcher.suggestionPage(choices: choices, page: newPage)
            if skillSuggestionPage != next.page {
                skillSuggestionPage = next.page
            }
            if let selectedID = selectedSkillPickID,
               next.items.contains(where: { $0.manifest.id == selectedID }) {
                return
            }
            selectedSkillPickID = next.items.first?.manifest.id
        }
    }

    private func skillSuggestionPager(
        page: Int,
        pageCount: Int,
        pageItems: [SkillSearchHit]
    ) -> some View {
        HStack(spacing: 2) {
            Button {
                skillSuggestionPage = max(0, page - 1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .disabled(page <= 0)
            .help(L10n.AI.Skills.pagePrevious)

            Text(L10n.AI.Skills.pageIndicator(page + 1, pageCount))
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Button {
                skillSuggestionPage = min(pageCount - 1, page + 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .disabled(page >= pageCount - 1)
            .help(L10n.AI.Skills.pageNext)
        }
        .opacity(pageItems.isEmpty ? 0.5 : 1)
    }

    /// 单行：选中态 + 标题 + 安装状态；简介走悬停浮层。
    private func skillChoiceRow(_ hit: SkillSearchHit, isSelected: Bool) -> some View {
        let manifest = hit.manifest
        return HStack(spacing: 6) {
            Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                .font(.system(size: 11))
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            Text(manifest.name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            skillInstallStatusLabel(manifest.installState)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
        )
        .background {
            skillInfoHoverAnchor(for: manifest)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            updateSkillInfoHover(id: manifest.id, hovering: hovering)
        }
        .onTapGesture {
            selectedSkillPickID = manifest.id
        }
    }

    private func skillInstallStatusLabel(_ state: SkillInstallState) -> some View {
        let installed = state != .catalogOnly
        return Text(installed ? L10n.AI.Skills.installStatusInstalled : L10n.AI.Skills.installStatusNotInstalled)
            .font(.system(size: 10))
            .foregroundStyle(installed ? Color.secondary : Color.orange)
            .lineLimit(1)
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

// MARK: - Skill chip hover (NSPopover)

/// 相对 chip 边界弹出的简介层；避免 SwiftUI `popover` 在横向 ScrollView 中锚点偏移与内容被撑高。
private struct SkillAttachedInfoPopoverAnchor: NSViewRepresentable {
    var isPresented: Bool
    var title: String
    var descriptionText: String
    var pageURL: URL?
    var onHoverChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onHoverChange: onHoverChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = false
        context.coordinator.anchorView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onHoverChange = onHoverChange
        context.coordinator.updateContent(
            title: title,
            descriptionText: descriptionText,
            pageURL: pageURL
        )
        if isPresented {
            context.coordinator.show(relativeTo: nsView)
        } else {
            context.coordinator.dismiss()
        }
    }

    final class Coordinator: NSObject, NSPopoverDelegate {
        var onHoverChange: (Bool) -> Void
        weak var anchorView: NSView?
        private var popover: NSPopover?
        private var hosting: NSHostingView<SkillAttachedInfoPopoverContent>?

        init(onHoverChange: @escaping (Bool) -> Void) {
            self.onHoverChange = onHoverChange
        }

        func updateContent(title: String, descriptionText: String, pageURL: URL?) {
            let root = SkillAttachedInfoPopoverContent(
                title: title,
                descriptionText: descriptionText,
                pageURL: pageURL,
                onHoverChange: { [weak self] hovering in
                    self?.onHoverChange(hovering)
                }
            )
            if let hosting {
                hosting.rootView = root
                hosting.invalidateIntrinsicContentSize()
                if let popover, popover.isShown {
                    let size = hosting.fittingSize
                    if size.width > 1, size.height > 1 {
                        popover.contentSize = size
                    }
                }
            } else {
                let view = NSHostingView(rootView: root)
                view.translatesAutoresizingMaskIntoConstraints = true
                hosting = view
            }
        }

        func show(relativeTo anchor: NSView) {
            guard anchor.window != nil else { return }
            guard let hosting else { return }
            // 等 SwiftUI 把 background 锚点 layout 成 chip 大小后再弹，避免箭头指空。
            let present = { [weak self] in
                guard let self else { return }
                guard anchor.window != nil, !anchor.bounds.isEmpty else { return }
                let size = hosting.fittingSize
                guard size.width > 1, size.height > 1 else { return }

                if let popover = self.popover, popover.isShown {
                    popover.contentSize = size
                    popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
                    return
                }

                let popover = NSPopover()
                popover.behavior = .applicationDefined
                popover.animates = false
                popover.delegate = self
                let controller = NSViewController()
                controller.view = hosting
                popover.contentViewController = controller
                popover.contentSize = size
                self.popover = popover
                popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
            }
            if anchor.bounds.isEmpty {
                DispatchQueue.main.async(execute: present)
            } else {
                present()
            }
        }

        func dismiss() {
            popover?.performClose(nil)
            popover = nil
        }

        func popoverDidClose(_ notification: Notification) {
            popover = nil
        }
    }
}

private struct SkillAttachedInfoPopoverContent: View {
    var title: String
    var descriptionText: String
    var pageURL: URL?
    var onHoverChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if descriptionText.isEmpty {
                Text(L10n.AI.Skills.chipNoDescription)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(descriptionText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let pageURL {
                Button {
                    NSWorkspace.shared.open(pageURL)
                } label: {
                    Label(L10n.AI.Skills.viewOnHub, systemImage: "safari")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.link)
                .help(pageURL.absoluteString)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 260, alignment: .leading)
        .fixedSize(horizontal: true, vertical: true)
        .onHover(perform: onHoverChange)
    }
}

