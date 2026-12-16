import SwiftUI

/// 将文件传输进度观察隔离在子视图，避免 `FileTransferCenter` 刷新整棵 ContentView。
struct PasteProgressBannerOverlay: View {
    @ObservedObject private var transferCenter = FileTransferCenter.shared
    var transientNoticeMessage: String?

    var body: some View {
        VStack(spacing: 8) {
            if let progress = transferCenter.activeProgress {
                transferProgressBanner(progress)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let transientNoticeMessage {
                Text(transientNoticeMessage)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 12)
        .animation(.easeInOut(duration: 0.2), value: transientNoticeMessage)
        // 只对显隐做动画；进度数值/文件名连跳时勿整条 banner easeInOut，否则文案会重影。
        .animation(.easeInOut(duration: 0.2), value: transferCenter.activeProgress != nil)
    }

    @ViewBuilder
    private func transferProgressBanner(_ progress: FileTransferCenter.ActiveProgress) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(progress.message)
                    .font(.callout)
                    .lineLimit(2)
                if progress.showsDeterminateProgress, let fraction = progress.progressFraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(L10n.Action.cancel) {
                FileOperations.cancelActiveTransfer()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// 将连接服务器 Sheet 触发隔离在子视图，避免 `ConnectServerCenter` 刷新整棵 ContentView。
struct ConnectServerSheetPresenter: ViewModifier {
    @ObservedObject private var connectServerCenter = ConnectServerCenter.shared
    @Binding var isPresented: Bool
    let hostWindow: NSWindow?
    let onMounted: (URL) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: connectServerCenter.presentSheetToken) { _ in
                guard hostWindow == NSApp.keyWindow else { return }
                isPresented = true
            }
            .sheet(isPresented: $isPresented) {
                ConnectServerSheet(
                    initialAddress: RecentServersStore.shared.bookmarks.first?.urlString ?? ""
                ) { mountURL in
                    onMounted(mountURL)
                }
            }
    }
}

extension View {
    func connectServerSheet(
        isPresented: Binding<Bool>,
        hostWindow: NSWindow?,
        onMounted: @escaping (URL) -> Void
    ) -> some View {
        modifier(
            ConnectServerSheetPresenter(
                isPresented: isPresented,
                hostWindow: hostWindow,
                onMounted: onMounted
            )
        )
    }
}

/// 本地快捷键监视：自行观察输出面板编辑态与快捷键设置，避免抬升到 ContentView 根。
struct ContentViewLocalShortcutMonitors: View {
    @ObservedObject private var outputPanelTextEditing = OutputPanelTextEditingCenter.shared
    @ObservedObject private var shortcutSettings = ShortcutSettingsStore.shared

    let isBarOrRenameEditing: Bool
    var isOutputPanelEditing: Binding<Bool>?
    let onNewWindow: () -> Void
    let onCopyPaths: () -> Void

    private var isAnyTextFieldEditing: Bool {
        isBarOrRenameEditing || outputPanelTextEditing.isActive
    }

    var body: some View {
        Group {
            LocalShortcutMonitor(
                binding: ShortcutBinding(keyCode: 45, modifiers: .command),
                isEnabled: !isAnyTextFieldEditing
            ) {
                onNewWindow()
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)


            LocalShortcutMonitor(
                binding: shortcutSettings.copyPathBinding,
                isEnabled: !isAnyTextFieldEditing
            ) {
                onCopyPaths()
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onReceive(outputPanelTextEditing.$isActive) { isActive in
            isOutputPanelEditing?.wrappedValue = isActive
        }
    }
}

/// 分离预览窗对宿主目录/Reveal 的 revision，避免挂在 ContentView 根上订阅 detachCoordinator。
struct ExplorerDetachedPreviewHostLane: View {
    @ObservedObject private var detachCoordinator = PreviewDetachCoordinator.shared
    let onDirectoryItemsInvalidated: (DirectoryItemsInvalidatedEvent) -> Void
    let onRevealInHost: (PreviewRevealInHostEvent) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onReceive(detachCoordinator.$directoryItemsInvalidatedRevision) { _ in
                guard let event = detachCoordinator.lastDirectoryItemsInvalidatedEvent else { return }
                onDirectoryItemsInvalidated(event)
            }
            .onReceive(detachCoordinator.$revealInHostRevision) { _ in
                guard let event = detachCoordinator.lastRevealInHostEvent else { return }
                onRevealInHost(event)
            }
    }
}

/// 仅活动窗处理的通知簇（Git / listing 单项 / 归档完成）。
struct ExplorerActiveTabNotificationLane: View {
    let isActiveExplorerTab: Bool
    let path: String
    let showGit: Bool
    let onGitWorkingTreeChanged: (String) -> Void
    let onListingItemChanged: (String) -> Void
    let onArchiveCompleted: (_ paths: [String], _ navigateIntoResult: Bool) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onReceive(NotificationCenter.default.publisher(for: .gitWorkingTreeMayHaveChanged)) { notification in
                guard isActiveExplorerTab, showGit else { return }
                guard let changedPath = notification.userInfo?[GitWorkingTreeRefreshCenter.pathUserInfoKey] as? String,
                      let currentRoot = GitRepositoryDetector.findRepoRoot(from: path),
                      let changedRoot = GitRepositoryDetector.findRepoRoot(from: changedPath),
                      GitRepositoryDetector.rootsEqual(currentRoot, changedRoot) else { return }
                onGitWorkingTreeChanged(path)
            }
            .onReceive(NotificationCenter.default.publisher(for: .directoryListingItemDidChange)) { notification in
                guard isActiveExplorerTab else { return }
                guard let changedPath = notification.userInfo?[DirectoryListingItemRefreshCenter.pathUserInfoKey] as? String else {
                    return
                }
                onListingItemChanged(changedPath)
            }
            .onReceive(NotificationCenter.default.publisher(for: .archiveOperationCompleted)) { notification in
                guard isActiveExplorerTab else { return }
                guard let paths = notification.userInfo?[ArchiveOperationNotifications.resultPathsKey] as? [String] else {
                    return
                }
                let navigateIntoResult = notification.userInfo?[ArchiveOperationNotifications.navigateIntoResultKey] as? Bool ?? false
                onArchiveCompleted(paths, navigateIntoResult)
            }
    }
}

/// 命令面板开关通知叶子。
struct CommandPaletteToggleLane: View {
    let hostWindow: NSWindow?
    let onToggle: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onReceive(NotificationCenter.default.publisher(for: .commandPaletteToggleRequested)) { _ in
                guard hostWindow == NSApp.keyWindow else { return }
                onToggle()
            }
    }
}
