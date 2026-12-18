import SwiftUI
import AppKit
import FileList

private enum OutputPanelFocusField: Hashable {
    case command
    case find
}

enum OutputPanelEmbedStyle {
    /// 窗口底部停靠：自带高度与拖拽条。
    case windowBottom
    /// 嵌入右侧/其它宿主：填满父视图，不读 bottom 显隐门闸。
    case fillContainer
}

struct OutputPanelView: View {
    @ObservedObject var layout: ExplorerWindowLayoutState
    var containerHeight: CGFloat = 800
    var maxPanelHeight: CGFloat = 800
    var embedStyle: OutputPanelEmbedStyle = .windowBottom
    let executionContext: OutputExecutionContext
    var onNavigateToDirectory: (String) -> Void = { _ in }
    var showsDockMoveActions: Bool = true
    /// 右侧「终端」标签内不再嵌套 Job/Shell 标签栏；底部「输出」仍保留。
    var showsJobTabBar: Bool = true
    @ObservedObject private var jobStore = JobStore.shared
    @ObservedObject private var settings = SnippetsSettings.shared
    @State private var findText = ""
    @State private var findNextToken: UInt = 0
    @State private var findMatchCount = 0
    @State private var commandDraft = ""
    @State private var commandHistories: [UUID: OutputCommandHistory] = [:]
    @State private var completionSessions: [UUID: OutputCommandCompletionSession] = [:]
    @State private var previousDirectories: [UUID: String] = [:]
    @State private var completionListHint: String?
    @State private var isHistoryPopoverPresented = false
    @State private var isOutputAreaActive = false
    /// 拖拽过程中的临时高度，避免每帧写 UserDefaults 导致抖动
    @State private var dragPanelHeight: CGFloat?
    @FocusState private var focusedField: OutputPanelFocusField?
    @State private var prefersCommandFieldFocus = false
    @State private var commandRefocusToken: UInt = 0
    @State private var isCommandInputExpanded = false
    @State private var multilineRefocusToken: UInt = 0
    /// 强制展开状态：用户主动点击省略号展开后，即使内容不再需要折叠也保持展开
    @State private var forceCommandExpanded = false

    /// 仅窗口底部宿主参与区域级折叠；fillContainer（右侧/底部分栏内）不受底部折叠污染。
    private var isEmbedContentCollapsed: Bool {
        embedStyle == .windowBottom && layout.isOutputPanelContentCollapsed
    }

    private var desiredPanelHeight: CGFloat {
        if isEmbedContentCollapsed {
            return OutputPanelMetrics.titleBarHeight
        }
        return dragPanelHeight ?? CGFloat(layout.outputPanelHeight)
    }

    private var clampedPanelHeight: CGFloat {
        OutputPanelMetrics.clampedPanelHeight(
            desired: desiredPanelHeight,
            containerHeight: containerHeight,
            isContentCollapsed: isEmbedContentCollapsed
        )
    }

    private var isOutputContextActive: Bool {
        isOutputAreaActive || focusedField != nil
    }

    private var isPresented: Bool {
        switch embedStyle {
        case .windowBottom: return layout.isBottomDockVisible
        case .fillContainer: return true
        }
    }

    var body: some View {
        if isPresented {
            Group {
                switch embedStyle {
                case .windowBottom:
                    panelContent
                        .frame(height: clampedPanelHeight)
                        .overlay(alignment: .top) {
                            if isEmbedContentCollapsed {
                                PanelSolidSeparatorView()
                                    .frame(height: OutputPanelMetrics.resizeHandleHeight)
                                    .offset(y: -OutputPanelMetrics.resizeHandleHeight)
                                    .allowsHitTesting(false)
                            } else {
                                OutputPanelResizeHandle(
                                    panelHeight: desiredPanelHeight,
                                    minHeight: OutputPanelMetrics.minimumExpandedChromeHeight,
                                    maxHeight: maxPanelHeight,
                                    onHeightChange: { dragPanelHeight = $0 },
                                    onDragEnded: { finalHeight in
                                        layout.outputPanelHeight = Double(finalHeight)
                                        dragPanelHeight = nil
                                    }
                                )
                                .frame(height: OutputPanelMetrics.resizeHandleHitHeight)
                                .offset(y: -OutputPanelMetrics.resizeHandleHitHeight / 2)
                                .zIndex(1)
                            }
                        }
                        .background(Color(nsColor: .windowBackgroundColor))
                        .background(OutputPanelWindowLayerInstaller())
                        .animation(nil, value: clampedPanelHeight)
                case .fillContainer:
                    panelContent
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .windowBackgroundColor))
                }
            }
            .onAppear {
                jobStore.ensureShellSessionIfNeeded()
            }
            .onChange(of: layout.isBottomDockVisible) { visible in
                guard embedStyle == .windowBottom else { return }
                if visible {
                    jobStore.ensureShellSessionIfNeeded()
                } else {
                    focusedField = nil
                    OutputPanelTextEditingCenter.shared.setActive(false)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .outputCommandFocusRequested)) { _ in
                prefersCommandFieldFocus = true
                focusedField = .command
                scheduleCommandFieldRefocus()
            }
            .onReceive(NotificationCenter.default.publisher(for: .outputPanelCommandExecuted)) { notification in
                guard let jobID = notification.userInfo?["jobID"] as? UUID,
                      let command = notification.userInfo?["command"] as? String else { return }
                recordCommandHistory(command, for: jobID)
            }
        }
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            if !isEmbedContentCollapsed, let job = jobStore.selectedJob {
                VStack(spacing: 0) {
                    terminalTopChrome
                        .layoutPriority(2)
                    outputArea(job: job)
                        .frame(minWidth: 0, minHeight: 0, maxHeight: .infinity)
                    bottomBar(job: job)
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .clipped()
                        .layoutPriority(1)
                        .onAppear { syncCommandDraft(for: job) }
                        .task(id: job.id) {
                            syncCommandDraft(for: job)
                        }
                        .onChange(of: jobStore.selectedJobID) { _ in
                            if let job = jobStore.selectedJob {
                                syncCommandDraft(for: job)
                                resetHistoryBrowsing(for: job.id)
                            }
                        }
                        .onChange(of: job.status) { status in
                            guard prefersCommandFieldFocus else { return }
                            switch status {
                            case .succeeded, .failed, .cancelled:
                                scheduleCommandFieldRefocus()
                            default:
                                break
                            }
                        }
                        .onChange(of: job.expandedContent) { _ in
                            syncCommandDraft(for: job)
                        }
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
            } else {
                terminalTopChrome
                if !isEmbedContentCollapsed {
                    Text(L10n.Snippets.Output.emptyHint)
                        .foregroundStyle(tabTheme.placeholder.color)
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                        .background(tabTheme.background.color)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(OutputPanelKeyMonitor(
            isFindActive: isOutputContextActive,
            isFindFieldFocused: focusedField == .find,
            isCommandFieldFocused: focusedField == .command,
            isInterruptEnabled: jobStore.selectedJob?.status == .running,
            onFind: { focusedField = .find },
            onFindNext: {
                requestFindNextMatch()
            },
            onInterrupt: {
                guard let job = jobStore.selectedJob, job.status == .running else { return }
                jobStore.cancel(jobID: job.id)
            }
        ))
    }

    private var tabTheme: OutputPanelTheme {
        settings.outputColorScheme.theme
    }

    private var jobTabBarTrailingIconCount: CGFloat {
        var count: CGFloat = 1 // close
        if showsDockMoveActions { count += 1 }
        if embedStyle == .windowBottom { count += 1 } // collapse
        return count
    }

    private var jobTabBarTrailingWidth: CGFloat {
        1 + jobTabBarTrailingIconCount * OutputPanelMetrics.titleBarIconWidth
    }

    /// 顶部 chrome：多 Job 时用标签栏；否则只保留单个「终端」标题 + 操作，避免套娃标签。
    @ViewBuilder
    private var terminalTopChrome: some View {
        if showsJobTabBar {
            jobTabBar
        } else if embedStyle == .windowBottom {
            terminalSoloChrome
        }
        // fillContainer 且无 Job 栏：由右侧/底部宿主标签提供标题与关闭。
    }

    private var terminalSoloChrome: some View {
        let theme = tabTheme
        return HStack(spacing: 0) {
            Text(L10n.Dock.Panel.terminal)
                .lineLimit(1)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.selectedTabText.color)
                .padding(.horizontal, 10)
                .frame(height: OutputPanelMetrics.titleBarHeight)
                .background(theme.selectedTabBackground.color)
                .contentShape(Rectangle())
                .contextMenu {
                    Button(L10n.Dock.Move.toTrailing) {
                        layout.movePanel(.output, to: .trailing)
                    }
                    Divider()
                    Button(L10n.Dock.Trailing.closeTab) {
                        // 确认逻辑在 dockStore.closeInstance（关最后一个 Output）内统一处理。
                        layout.dockStore.closeKind(.output)
                    }
                }

            Spacer(minLength: 0)

            terminalChromeTrailingActions(theme: theme)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .background(theme.tabBarBackground.color)
        .id(settings.outputColorScheme)
    }

    private var jobTabBar: some View {
        let theme = tabTheme
        let trailingWidth = jobTabBarTrailingWidth
        // 标签可滚动；右侧 ⋯/折叠/关闭用 overlay 钉住，窄栏时也不被挤掉。
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: 0) {
                ForEach(Array(jobStore.jobs.enumerated()), id: \.element.id) { index, job in
                    if index > 0 {
                        Rectangle()
                            .fill(theme.tabSeparator.color)
                            .frame(width: 1)
                            .frame(maxHeight: .infinity)
                    }
                    jobTabChip(job: job, theme: theme)
                }
            }
            .frame(height: OutputPanelMetrics.titleBarHeight)
            .padding(.trailing, trailingWidth)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .overlay(alignment: .trailing) {
            terminalChromeTrailingActions(theme: theme)
                .frame(width: trailingWidth, height: OutputPanelMetrics.titleBarHeight)
                .background(theme.tabBarBackground.color)
        }
        .frame(minWidth: trailingWidth, maxWidth: .infinity)
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .clipped()
        .background(theme.tabBarBackground.color)
        .id(settings.outputColorScheme)
    }

    @ViewBuilder
    private func terminalChromeTrailingActions(theme: OutputPanelTheme) -> some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(theme.tabSeparator.color)
                .frame(width: 1)
                .frame(maxHeight: .infinity)

            if showsDockMoveActions {
                OutputPanelDockMenuButton(
                    iconColor: theme.tabBarIcon.nsColor,
                    showsMoveToTrailing: embedStyle == .windowBottom,
                    onMoveToTrailing: { layout.movePanel(.output, to: .trailing) },
                    onMoveToBottom: { layout.movePanel(.output, to: .bottom) },
                    onNewBottomPanel: { layout.addOutputPanel(in: .bottom) }
                )
                .frame(
                    width: OutputPanelMetrics.titleBarIconWidth,
                    height: OutputPanelMetrics.titleBarHeight
                )
                .help(L10n.Dock.Move.menu)
            }

            if embedStyle == .windowBottom {
                titleBarIconButton(
                    systemName: layout.isOutputPanelContentCollapsed ? "chevron.up" : "chevron.down",
                    tooltip: layout.isOutputPanelContentCollapsed ? L10n.Snippets.Output.expand : L10n.Snippets.Output.collapse,
                    theme: theme
                ) {
                    layout.isOutputPanelContentCollapsed.toggle()
                }
            }

            titleBarIconButton(
                systemName: "xmark",
                tooltip: L10n.Snippets.Output.closePanel,
                theme: theme
            ) {
                if embedStyle == .fillContainer {
                    layout.dockStore.closeKind(.output)
                } else {
                    guard jobStore.confirmCloseOutputPanelIfNeeded() else { return }
                    jobStore.closeOutputPanel(clearJobs: false, keepRunningJobs: true)
                }
            }
        }
    }

    private func jobTabTitle(for job: JobRecord) -> String {
        // 交互式 Shell 会话在标签上统一显示「终端」，避免硬编码 Shell。
        if case .shellSession = job.source {
            return L10n.Dock.Panel.terminal
        }
        if job.isAIAction {
            let title = job.displayTitle
            return L10n.AI.Processes.outputTabTitle(title)
        }
        // 旧会话可能仍存 "Shell" 字面名。
        if job.snippetName.compare("Shell", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            return L10n.Dock.Panel.terminal
        }
        return job.snippetName
    }

    private func jobTabChip(job: JobRecord, theme: OutputPanelTheme) -> some View {
        let isSelected = jobStore.selectedJobID == job.id
        return HStack(alignment: .center, spacing: 4) {
            Text(jobTabTitle(for: job))
                .lineLimit(1)
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? theme.selectedTabText.color : theme.unselectedTabText.color)
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(Rectangle())
                .onTapGesture {
                    jobStore.selectedJobID = job.id
                }

            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(
                    (isSelected ? theme.selectedTabText.color : theme.unselectedTabText.color)
                        .opacity(0.75)
                )
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
                .onTapGesture {
                    jobStore.removeJob(id: job.id)
                }
        }
        .padding(.horizontal, 10)
        .frame(height: OutputPanelMetrics.titleBarHeight, alignment: .center)
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: 180, alignment: .leading)
        .background(
            Rectangle()
                .fill(isSelected ? theme.selectedTabBackground.color : theme.unselectedTabBackground.color)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            closeCurrentJobTab(jobID: job.id)
        }
        .contextMenu {
            Button(L10n.Snippets.Output.closeCurrent) {
                jobStore.removeJob(id: job.id)
            }

            Button(L10n.Snippets.Output.closeOthers) {
                jobStore.removeOtherJobs(keeping: job.id)
            }

            Button(L10n.Snippets.Output.closeAll) {
                jobStore.removeAllJobs()
            }
        }
    }

    private func titleBarIconButton(
        systemName: String,
        tooltip: String,
        theme: OutputPanelTheme,
        action: @escaping () -> Void
    ) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.tabBarIcon.color)
            .frame(
                width: OutputPanelMetrics.titleBarIconWidth,
                height: OutputPanelMetrics.titleBarHeight,
                alignment: .center
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .instantHoverTooltip(tooltip)
    }

    private func outputArea(job: JobRecord) -> some View {
        VStack(spacing: 0) {
            if job.status == .failed {
                failureBanner(job: job)
            }
            outputText(job: job)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            isOutputAreaActive = true
            focusedField = nil
            prefersCommandFieldFocus = false
            collapseCommandInput()
        }
    }

    private func bottomBar(job: JobRecord) -> some View {
        VStack(spacing: 0) {
            Divider()
            if let completionListHint {
                Text(completionListHint)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(OutputPanelStyle.commandTextColor.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .lineLimit(3)
            }
            HStack(alignment: commandBarAlignment(for: job), spacing: 10) {
                commandBarGroup(for: job)
                    .frame(minWidth: 0, maxWidth: .infinity)
                findTextField
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minWidth: 0, maxWidth: .infinity)
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(OutputPanelStyle.commandBarBackgroundColor)
        .focusedValue(\.textFieldEditing, focusedField != nil)
        .background(TextEditingKeyMonitor(isActive: focusedField != nil))
    }

    private func commandBarAlignment(for job: JobRecord) -> VerticalAlignment {
        isCommandInputExpanded ? .top : .center
    }

    private func effectiveCommand(for job: JobRecord) -> String {
        // 如果有 commandDraft（非空或刚编辑过），优先使用它
        if !commandDraft.isEmpty {
            return commandDraft
        }
        return job.expandedContent
    }

    private func commandNeedsCollapse(for job: JobRecord) -> Bool {
        // 如果用户强制展开，即使内容本身不需要折叠也保持展开状态
        guard !forceCommandExpanded else { return true }
        return OutputCommandPreview.needsCollapse(effectiveCommand(for: job))
    }

    private func collapseCommandInput() {
        guard isCommandInputExpanded else { return }
        isCommandInputExpanded = false
        forceCommandExpanded = false
    }

    private func commandBarGroup(for job: JobRecord) -> some View {
        let expanded = isCommandInputExpanded
        return VStack(alignment: .leading, spacing: 4) {
            // 主输入行
            HStack(alignment: expanded ? .top : .center, spacing: 0) {
                commandInputContent(for: job)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                // 单行/多行切换按钮（仅在需要折叠时显示）
                if commandNeedsCollapse(for: job) {
                    singleLineToggleButton(for: job)
                        .padding(.top, expanded ? 4 : 0)
                }
                commandHistoryButton(job: job)
                    .padding(.top, expanded ? 4 : 0)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            // 执行按钮（仅在展开多行时显示，靠右对齐）
            if expanded {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    runButton(for: job)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .modifier(OutputCommandInputChromeStyle(isExpanded: expanded, colorScheme: settings.outputColorScheme))
    }

    /// 执行按钮
    private func runButton(for job: JobRecord) -> some View {
        Button {
            rerunCommand(for: job)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .bold))
                Text(L10n.Snippets.Output.runCommand)
                    .font(.system(size: 11))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.accentColor)
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .help(L10n.Snippets.Output.runCommand)
    }

    /// 单行/多行切换按钮
    private func singleLineToggleButton(for job: JobRecord) -> some View {
        Button {
            if isCommandInputExpanded {
                collapseCommandInput()
            } else {
                expandToMultiline(for: job)
            }
        } label: {
            Image(systemName: isCommandInputExpanded ? "chevron.down" : "arrow.up.and.down.text.horizontal")
                .font(.system(size: NSFont.systemFontSize, weight: .medium))
                .foregroundStyle(OutputPanelStyle.commandFieldTextColor.opacity(0.85))
                .frame(width: 28, height: 22)
        }
        .buttonStyle(.plain)
        .help(isCommandInputExpanded ? L10n.Snippets.Output.collapseCommand : L10n.Snippets.Output.expandCommand)
    }

    @ViewBuilder
    private func commandInputContent(for job: JobRecord) -> some View {
        if commandNeedsCollapse(for: job) {
            if isCommandInputExpanded {
                expandedCommandInput(for: job)
            } else {
                collapsedCommandInput(for: job)
            }
        } else {
            commandTextField(for: job)
        }
    }

    private func collapsedCommandInput(for job: JobRecord) -> some View {
        let preview = OutputCommandPreview.collapsedLine(effectiveCommand(for: job))
        return HStack(spacing: 0) {
            // 显示预览文本（点击展开为多行）
            Text(preview)
                .font(.system(size: NSFont.systemFontSize, design: .monospaced))
                .foregroundStyle(OutputPanelStyle.commandFieldTextColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    expandToMultiline(for: job)
                }
        }
    }

    /// 展开为多行编辑器
    private func expandToMultiline(for job: JobRecord) {
        ensureFullCommandDraft(for: job)
        isCommandInputExpanded = true
        forceCommandExpanded = true

        let preferredEditor = OutputCommandPreview.expandedEditorHeight(for: commandDraft)
        let requiredPanel = OutputCommandPreview.minimumPanelHeight(
            forExpandedEditorHeight: preferredEditor,
            hasCompletionHint: completionListHint != nil
        )
        if clampedPanelHeight < requiredPanel {
            layout.outputPanelHeight = Double(min(requiredPanel, maxPanelHeight))
        }

        multilineRefocusToken &+= 1
    }

    private func expandedCommandEditorHeight(for command: String) -> CGFloat {
        OutputCommandPreview.resolvedExpandedEditorHeight(
            for: command,
            panelHeight: clampedPanelHeight,
            hasCompletionHint: completionListHint != nil
        )
    }

    private func expandedCommandInput(for job: JobRecord) -> some View {
        OutputCommandMultilineField(
            text: $commandDraft,
            isEnabled: true,
            refocusToken: multilineRefocusToken,
            colorScheme: settings.outputColorScheme,
            onFocusChange: { focused in
                if focused {
                    focusedField = .command
                    isOutputAreaActive = false
                    prefersCommandFieldFocus = true
                } else if focusedField == .command {
                    focusedField = nil
                    prefersCommandFieldFocus = false
                }
            },
            onSubmit: {
                rerunCommand(for: job)
            }
        )
        .frame(height: expandedCommandEditorHeight(for: commandDraft), alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commandTextField(for job: JobRecord) -> some View {
        OutputCommandField(
            text: $commandDraft,
            isEnabled: true,
            refocusToken: commandRefocusToken,
            colorScheme: settings.outputColorScheme,
            onFocusChange: { focused in
                if focused {
                    focusedField = .command
                    isOutputAreaActive = false
                    prefersCommandFieldFocus = true
                } else if focusedField == .command {
                    focusedField = nil
                    prefersCommandFieldFocus = false
                }
            },
            onSubmit: {
                rerunCommand(for: job)
            },
            onHistoryNavigate: { direction in
                navigateCommandHistory(for: job.id, direction: direction)
            },
            onTabComplete: { line, cursor in
                completeCommand(for: job.id, line: line, cursor: cursor)
            },
            onCompletionSessionReset: {
                resetCompletionSession(for: job.id)
            },
            onControlC: { action in
                handleCommandControlC(action, jobID: job.id)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func commandHistoryButton(job: JobRecord) -> some View {
        let isDisabled = commandHistories[job.id]?.entries.isEmpty ?? true
        return Button {
            isHistoryPopoverPresented.toggle()
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: NSFont.systemFontSize, weight: .regular))
                .foregroundStyle(
                    OutputPanelStyle.commandFieldTextColor.opacity(isDisabled ? 0.35 : 1)
                )
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .frame(width: 28, height: 22)
        .padding(.trailing, 4)
        .disabled(isDisabled)
        .popover(isPresented: $isHistoryPopoverPresented, arrowEdge: .top) {
            commandHistoryPopoverContent(jobID: job.id)
        }
    }

    private func commandHistoryPopoverContent(jobID: UUID) -> some View {
        let entries = (commandHistories[jobID]?.entries ?? []).reversed()
        return VStack(alignment: .leading, spacing: 8) {
            if entries.isEmpty {
                Text("No history")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, command in
                            commandHistoryRow(
                                jobID: jobID,
                                command: command,
                                displayIndex: index + 1
                            )
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(8)
        .frame(width: 400, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func commandHistoryRow(jobID: UUID, command: String, displayIndex: Int) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(String(format: "%2d", displayIndex))
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundStyle(OutputPanelStyle.historyRunButtonIcon)
                    .frame(width: 30, alignment: .center)
                    .frame(maxHeight: .infinity)
                    .background(OutputPanelStyle.historyRunButtonFill.opacity(0.85))
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(OutputPanelStyle.historyRunButtonBorder.opacity(0.35))
                            .frame(width: 1)
                    }

                Text(command)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(OutputPanelStyle.commandTextColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 8)
                    .padding(.vertical, 4)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                commandDraft = command
                resetHistoryBrowsing(for: jobID)
                focusedField = .command
                isHistoryPopoverPresented = false
            }

            ZStack {
                Color.clear
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(OutputPanelStyle.historyRunButtonIcon)
            }
            .frame(width: 28)
            .frame(maxHeight: .infinity)
            .background(OutputPanelStyle.historyRunButtonFill)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(OutputPanelStyle.historyRunButtonBorder.opacity(0.35))
                    .frame(width: 1)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                executeHistoryCommand(jobID: jobID, command: command)
            }
            .help(L10n.Snippets.Output.runHistoryCommand)
        }
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(OutputPanelStyle.commandBackgroundColor.opacity(0.9))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(OutputPanelStyle.commandBorderColor.opacity(0.4), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func executeHistoryCommand(jobID: UUID, command: String) {
        guard let job = jobStore.jobs.first(where: { $0.id == jobID }) else { return }
        guard job.status != .running else { return }

        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let currentDirectory = executionContext.cwd
        jobStore.executeInPlace(
            jobID: jobID,
            rawCommand: trimmed,
            context: executionContext,
            previousDirectory: previousDirectories[jobID],
            onDirectoryChange: { newDirectory in
                previousDirectories[jobID] = currentDirectory
                onNavigateToDirectory(newDirectory)
            }
        )
        recordCommandHistory(trimmed, for: jobID)
        resetCompletionSession(for: jobID)
        completionListHint = nil
        isHistoryPopoverPresented = false
    }

    private var findTextField: some View {
        HStack(spacing: 4) {
            if focusedField != .find {
                Button {
                    collapseCommandInput()
                    focusedField = .find
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: NSFont.systemFontSize, weight: .regular))
                        .foregroundStyle(OutputPanelStyle.commandFieldTextColor.opacity(0.85))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(L10n.Snippets.Output.find)
            }

            OutputFindField(
                text: $findText,
                isFocused: Binding(
                    get: { focusedField == .find },
                    set: { focused in
                        if focused {
                            collapseCommandInput()
                            focusedField = .find
                            isOutputAreaActive = false
                            prefersCommandFieldFocus = false
                        } else if focusedField == .find {
                            focusedField = nil
                        }
                    }
                ),
                colorScheme: settings.outputColorScheme,
                onSubmit: {
                    requestFindNextMatch()
                }
            )
            .frame(minWidth: 0, maxWidth: .infinity)

            if !findText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    requestFindNextMatch()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: NSFont.systemFontSize, weight: .regular))
                        .foregroundStyle(OutputPanelStyle.commandFieldTextColor.opacity(0.85))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .help(L10n.Preview.Toolbar.nextMatch)
            }
        }
        // 窄右栏时允许收缩，避免底栏把整个 Output（含标签栏）撑破后左右裁切。
        .frame(minWidth: focusedField == .find ? 72 : 28, idealWidth: 176, maxWidth: 176)
        .modifier(OutputCommandInputChromeStyle(isExpanded: false, colorScheme: settings.outputColorScheme))
        .onChange(of: findText) { _ in
            findNextToken = 0
        }
    }

    private func failureBanner(job: JobRecord) -> some View {
        HStack(spacing: 8) {
            Text(L10n.Snippets.Output.commandFailed(Int(job.exitCode ?? -1)))
                .font(.caption)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(L10n.AI.Explain.button) {
                explainFailureWithAI(job)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .tint(.white)
        }
        .padding(6)
        .background(Color.red.opacity(0.85))
    }

    private func explainFailureWithAI(_ job: JobRecord) {
        _ = layout.focusOrCreatePanel(.ai, defaultRegion: .bottom)
        let stdoutTail = String(job.stdout.suffix(2500))
        let stderrTail = String(job.stderr.suffix(4000))
        let prompt = L10n.AI.Explain.prompt(
            cwd: job.workingDirectory ?? executionContext.cwd,
            command: job.displayCommand.isEmpty ? job.expandedContent : job.displayCommand,
            exitCode: Int(job.exitCode ?? -1),
            stderr: stderrTail,
            stdout: stdoutTail
        )
        ActiveWindowAICenter.shared
            .resolveChat(preferredLayout: layout)
            .sendExternalPrompt(prompt)
    }

    private func outputText(job: JobRecord) -> some View {
        OutputPanelOutputScrollView(
            job: job,
            findText: findText,
            findNextToken: findNextToken,
            findMatchCount: $findMatchCount,
            colorScheme: settings.outputColorScheme
        )
    }

    private func syncCommandDraft(for job: JobRecord) {
        // 新标签页打开时，命令输入框保持为空
        commandDraft = ""
        isCommandInputExpanded = false
        forceCommandExpanded = false
    }

    /// `commandDraft` 始终保存完整命令；若被折叠预览污染则还原为 job 原文。
    private func ensureFullCommandDraft(for job: JobRecord) {
        let jobFull = job.expandedContent
        guard !jobFull.isEmpty else { return }
        if commandDraft.isEmpty
            || commandDraft == OutputCommandPreview.collapsedLine(jobFull)
            || (jobFull.contains("\n") && !commandDraft.contains("\n")) {
            commandDraft = jobFull
        }
    }

    private func rerunCommand(for job: JobRecord) {
        let trimmed = commandDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard job.status != .running else { return }

        prefersCommandFieldFocus = true
        // 执行后清空命令输入框并收起多行编辑器
        commandDraft = ""
        isCommandInputExpanded = false
        forceCommandExpanded = false

        let currentDirectory = executionContext.cwd
        jobStore.rerunEditedCommand(
            fromJobID: job.id,
            content: trimmed,
            context: executionContext,
            previousDirectory: previousDirectories[job.id],
            onDirectoryChange: { newDirectory in
                previousDirectories[job.id] = currentDirectory
                onNavigateToDirectory(newDirectory)
            }
        )
        recordCommandHistory(trimmed, for: job.id)
        resetCompletionSession(for: job.id)
        completionListHint = nil
    }

    private func recordCommandHistory(_ command: String, for jobID: UUID) {
        var history = commandHistories[jobID] ?? OutputCommandHistory()
        history.record(command)
        commandHistories[jobID] = history
    }

    private func resetHistoryBrowsing(for jobID: UUID) {
        guard var history = commandHistories[jobID] else { return }
        history.resetBrowsing()
        commandHistories[jobID] = history
    }

    private func navigateCommandHistory(
        for jobID: UUID,
        direction: OutputCommandHistoryDirection
    ) -> String? {
        var history = commandHistories[jobID] ?? OutputCommandHistory()
        guard let value = history.step(direction, currentDraft: commandDraft) else { return nil }
        commandHistories[jobID] = history
        commandDraft = value
        return value
    }

    private func completeCommand(
        for jobID: UUID,
        line: String,
        cursor: Int
    ) -> OutputCommandCompletionResult? {
        var session = completionSessions[jobID] ?? OutputCommandCompletionSession()
        let request = OutputCommandCompletionRequest(
            line: line,
            cursor: cursor,
            cwd: executionContext.cwd
        )
        let result = OutputCommandCompleter.complete(
            request: request,
            session: &session,
            candidatesProvider: nil
        )
        completionSessions[jobID] = session
        if let list = result?.listForDisplay, !list.isEmpty {
            completionListHint = list.joined(separator: "  ")
        } else if result != nil {
            completionListHint = nil
        }
        if let result {
            commandDraft = result.line
        }
        return result
    }

    private func resetCompletionSession(for jobID: UUID) {
        completionSessions[jobID] = OutputCommandCompletionSession()
        completionListHint = nil
    }

    private func scheduleCommandFieldRefocus() {
        commandRefocusToken &+= 1
        focusedField = .command
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard prefersCommandFieldFocus else { return }
            commandRefocusToken &+= 1
            focusedField = .command
        }
    }

    private func handleCommandControlC(_ action: OutputCommandControlCAction, jobID: UUID) {
        switch action {
        case .clearInput:
            commandDraft = ""
            resetCompletionSession(for: jobID)
            completionListHint = nil
        case .closeCurrentJobTab:
            closeCurrentJobTab(jobID: jobID)
        }
    }

    private func closeCurrentJobTab(jobID: UUID) {
        commandHistories.removeValue(forKey: jobID)
        completionSessions.removeValue(forKey: jobID)
        previousDirectories.removeValue(forKey: jobID)
        isHistoryPopoverPresented = false
        prefersCommandFieldFocus = false
        focusedField = nil
        jobStore.removeJob(id: jobID)
    }

    private func requestFindNextMatch() {
        guard !findText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if let selectedJobID = jobStore.selectedJobID {
            NotificationCenter.default.post(
                name: .outputPanelFindNextRequested,
                object: nil,
                userInfo: ["jobID": selectedJobID]
            )
        }
        findNextToken &+= 1
    }
}

private struct OutputPanelOutputScrollView: View {
    let job: JobRecord
    let findText: String
    let findNextToken: UInt
    @Binding var findMatchCount: Int
    let colorScheme: OutputPanelColorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            OutputPanelOutputTextView(
                jobID: job.id,
                stdout: job.stdout,
                stderr: job.stderr,
                isRunning: job.status == .running,
                findText: findText,
                findNextToken: findNextToken,
                findMatchCount: $findMatchCount,
                emptyPlaceholder: L10n.Snippets.Output.noOutput,
                colorScheme: colorScheme
            )

            if job.stdout.isEmpty, job.stderr.isEmpty {
                Text(L10n.Snippets.Output.noOutput)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(OutputPanelStyle.placeholderColor)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .background(OutputPanelStyle.backgroundColor)
    }
}

private enum OutputCapsuleFieldMetrics {
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 7
    static let innerControlHeight: CGFloat = 22
    static var chromeHeight: CGFloat { verticalPadding * 2 + innerControlHeight }
}

private struct OutputCommandInputChromeStyle: ViewModifier {
    var isExpanded: Bool
    var colorScheme: OutputPanelColorScheme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, OutputCapsuleFieldMetrics.horizontalPadding)
            .padding(.vertical, isExpanded ? 6 : OutputCapsuleFieldMetrics.verticalPadding)
            .frame(minHeight: isExpanded ? nil : OutputCapsuleFieldMetrics.chromeHeight)
            .background(
                RoundedRectangle(cornerRadius: isExpanded ? 10 : 18, style: .continuous)
                    .fill(colorScheme.theme.commandFieldBackground.color)
            )
            .overlay(
                RoundedRectangle(cornerRadius: isExpanded ? 10 : 18, style: .continuous)
                    .strokeBorder(
                        isExpanded
                            ? colorScheme.theme.commandFocusBorder.color.opacity(0.5)
                            : colorScheme.theme.commandFieldInactiveBorder.color,
                        lineWidth: 1
                    )
            )
            .shadow(
                color: isExpanded ? colorScheme.theme.commandFocusBorder.color.opacity(0.12) : .clear,
                radius: 8,
                y: 2
            )
    }
}

private struct OutputPanelKeyMonitor: NSViewRepresentable {
    let isFindActive: Bool
    let isFindFieldFocused: Bool
    let isCommandFieldFocused: Bool
    let isInterruptEnabled: Bool
    let onFind: () -> Void
    let onFindNext: () -> Void
    let onInterrupt: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFind: onFind, onFindNext: onFindNext, onInterrupt: onInterrupt)
    }

    func makeNSView(context: Context) -> PassThroughKeyMonitorNSView {
        let view = PassThroughKeyMonitorNSView()
        context.coordinator.install(on: view)
        return view
    }

    func updateNSView(_ nsView: PassThroughKeyMonitorNSView, context: Context) {
        context.coordinator.isFindActive = isFindActive
        context.coordinator.isFindFieldFocused = isFindFieldFocused
        context.coordinator.isCommandFieldFocused = isCommandFieldFocused
        context.coordinator.isInterruptEnabled = isInterruptEnabled
    }

    final class Coordinator {
        var isFindActive: Bool
        var isFindFieldFocused: Bool
        var isCommandFieldFocused: Bool
        var isInterruptEnabled: Bool
        let onFind: () -> Void
        let onFindNext: () -> Void
        let onInterrupt: () -> Void
        private var monitor: Any?

        init(onFind: @escaping () -> Void, onFindNext: @escaping () -> Void, onInterrupt: @escaping () -> Void) {
            self.onFind = onFind
            self.onFindNext = onFindNext
            self.onInterrupt = onInterrupt
            self.isFindActive = false
            self.isFindFieldFocused = false
            self.isCommandFieldFocused = false
            self.isInterruptEnabled = false
        }

        func install(on view: NSView) {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event)
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            if isFindFieldFocused, (event.keyCode == 36 || event.keyCode == 76) {
                onFindNext()
                return nil
            }
            switch OutputPanelKeyboard.action(
                for: event,
                isFindActive: isFindActive,
                isCommandFieldFocused: isCommandFieldFocused,
                isInterruptEnabled: isInterruptEnabled
            ) {
            case .interrupt:
                onInterrupt()
                return nil
            case .find:
                onFind()
                return nil
            case nil:
                return event
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
