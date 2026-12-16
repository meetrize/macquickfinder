import SwiftUI
import AppKit
import FileList

struct FilePreviewSessionHost: View {
    let hostWindowID: UUID
    let paneID: ExplorerPaneID
    let selectedItem: FileItem
    @Binding var showPreview: Bool
    @ObservedObject var chrome: ExplorerPaneChromeState
    let directoryPath: String
    let directoryItems: [FileItem]
    let sortOrder: SortOrder
    let showHiddenFiles: Bool
    let autoCalculateDirectorySizes: Bool
    /// 不用 `@ObservedObject`：全局元数据 revision 不应重绘整棵预览宿主。
    let metadataOverlay: DirectoryMetadataOverlay
    let onNavigate: (String) -> Void
    let onOpenItem: (FileItem) -> Void
    let onOpenTerminalAtPath: (String) -> Void
    /// 标签宿主已有关闭/切换时隐藏折叠与关闭钮，并强制展开内容。
    var showsCollapseAndClose: Bool = true
    /// 不用 `@ObservedObject`：仅跟踪 placement，避免其它 revision 重绘预览内容。
    let detachCoordinator: PreviewDetachCoordinator

    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppPreferences.Preview.folderContents)
    private var previewFolderContents = false
    @StateObject private var session: PreviewSession
    @State private var detachPlacement: PreviewPlacement

    private var isEffectivelyCollapsed: Bool {
        showsCollapseAndClose && chrome.isPreviewContentCollapsed
    }

    init(
        hostWindowID: UUID,
        paneID: ExplorerPaneID,
        selectedItem: FileItem,
        showPreview: Binding<Bool>,
        chrome: ExplorerPaneChromeState,
        directoryPath: String,
        directoryItems: [FileItem],
        sortOrder: SortOrder,
        showHiddenFiles: Bool,
        autoCalculateDirectorySizes: Bool,
        metadataOverlay: DirectoryMetadataOverlay,
        onNavigate: @escaping (String) -> Void,
        onOpenItem: @escaping (FileItem) -> Void,
        onOpenTerminalAtPath: @escaping (String) -> Void,
        showsCollapseAndClose: Bool = true,
        detachCoordinator: PreviewDetachCoordinator
    ) {
        self.hostWindowID = hostWindowID
        self.paneID = paneID
        self.selectedItem = selectedItem
        _showPreview = showPreview
        self.chrome = chrome
        self.directoryPath = directoryPath
        self.directoryItems = directoryItems
        self.sortOrder = sortOrder
        self.showHiddenFiles = showHiddenFiles
        self.autoCalculateDirectorySizes = autoCalculateDirectorySizes
        self.metadataOverlay = metadataOverlay
        self.onNavigate = onNavigate
        self.onOpenItem = onOpenItem
        self.onOpenTerminalAtPath = onOpenTerminalAtPath
        self.showsCollapseAndClose = showsCollapseAndClose
        self.detachCoordinator = detachCoordinator
        _detachPlacement = State(initialValue: detachCoordinator.placement)
        // 按 (窗口, 栏) 复用内联会话，避免每次选中新建 PreviewSession + 拆掉旧树。
        let session = PreviewSessionStore.shared.existingInlineSession(
            hostWindowID: hostWindowID,
            paneID: paneID
        ) ?? PreviewSession(hostWindowID: hostWindowID, paneID: paneID, file: selectedItem)
        if session.file.id != selectedItem.id {
            session.replaceInlineFile(selectedItem)
        }
        _session = StateObject(wrappedValue: session)
        PreviewSessionStore.shared.register(session)
    }

    private var canDetachPreview: Bool {
        PreviewCapability.canDetach(session: session, selectedItem: selectedItem)
    }

    private var previewToolbarTitleMaxWidth: CGFloat {
        session.isShowingFolderChildPreview ? 56 : 72
    }

    var body: some View {
        VStack(spacing: 0) {
            PreviewChromeView(
                session: session,
                // 标题跟列表选中走；session 尚未 replace 时也显示当前文件名。
                title: selectedItem.name,
                titleMaxWidth: previewToolbarTitleMaxWidth,
                isContentCollapsed: isEffectivelyCollapsed,
                placement: .inlinePanel,
                actions: PreviewChromeActions(
                    onToggleCollapse: showsCollapseAndClose
                        ? { chrome.isPreviewContentCollapsed.toggle() }
                        : nil,
                    onBackFromFolderChild: { session.folderInlineChild = nil },
                    onDetach: canDetachPreview ? { detachPreview() } : nil,
                    onClose: showsCollapseAndClose ? { showPreview = false } : nil
                )
            )

            Divider()
            if !isEffectivelyCollapsed {
                inlinePreviewContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .previewSessionInteractions(session)
        .focusedValue(\.previewDetachCommands, PreviewDetachCommands(
            canDetach: canDetachPreview,
            canDock: {
                if case .detached(let sessionID, _) = detachPlacement {
                    return sessionID == session.id
                }
                return false
            }(),
            detachPreview: detachPreview,
            dockPreview: dockPreview
        ))
        .onReceive(detachCoordinator.$placement) { detachPlacement = $0 }
        .onDisappear {
            guard !session.location.isDetached else { return }
            PreviewSessionStore.shared.remove(session.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .contentSearchRevealMatch)) { notification in
            guard let request = ContentSearchRevealNotification.request(from: notification),
                  request.hostWindowID == hostWindowID else {
                return
            }
            applyContentSearchReveal(request: request)
        }
        .onAppear {
            applyContentSearchReveal()
        }
        .onChange(of: selectedItem.id) { _ in
            // 选中变化时立刻对齐 session，避免子视图首帧仍用上一文件内容。
            if session.file.id != selectedItem.id || session.folderInlineChild != nil {
                session.replaceInlineFile(selectedItem)
            }
            applyContentSearchReveal()
        }
        .task(id: selectedItem.id) {
            if session.file.id != selectedItem.id || session.folderInlineChild != nil {
                session.replaceInlineFile(selectedItem)
            }
        }
        .onChange(of: previewFolderContents) { enabled in
            if !enabled {
                session.folderInlineChild = nil
            }
        }
        .onChange(of: session.contentLoadedItemID) { loadedID in
            guard loadedID == selectedItem.id else { return }
            applyContentSearchReveal()
            ContentSearchRevealNotification.clearPending(for: hostWindowID)
        }
    }

    private func applyContentSearchReveal(request: ContentSearchRevealRequest? = nil) {
        let revealRequest: ContentSearchRevealRequest?
        if let request {
            revealRequest = request
        } else {
            revealRequest = ContentSearchRevealNotification.pending(for: hostWindowID, fileID: selectedItem.id)
        }

        guard let revealRequest, revealRequest.fileID == selectedItem.id else { return }
        // 推迟到下一轮 runloop，避开 onAppear/onChange 视图更新周期内发布状态。
        let session = session
        DispatchQueue.main.async {
            session.revealContentSearchMatch(
                lineNumber: revealRequest.lineNumber,
                query: revealRequest.query,
                matchStartUTF16: revealRequest.matchStartUTF16
            )
        }
    }

    @ViewBuilder
    private var inlinePreviewContent: some View {
        if let folderInlineChild = session.folderInlineChild {
            // 仅文件夹子项预览需要独立身份；普通选中切换靠 selectedItem + .task(id:)。
            FileContentView(session: session, inlineSelectedItem: folderInlineChild)
                .id(folderInlineChild.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if selectedItem.isDirectory {
            FolderPreviewView(
                folder: selectedItem,
                showHiddenFiles: showHiddenFiles,
                autoCalculateDirectorySizes: autoCalculateDirectorySizes,
                metadataOverlay: metadataOverlay,
                showContentsList: previewFolderContents,
                onNavigate: onNavigate,
                onOpenFolder: { onOpenItem(selectedItem) },
                onOpenTerminal: { onOpenTerminalAtPath(selectedItem.id) },
                onPreviewChild: { session.folderInlineChild = $0 },
                onOpenChild: onOpenItem
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            FileContentView(session: session, inlineSelectedItem: selectedItem)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func detachPreview() {
        detachCoordinator.detach(
            session: session,
            directoryPath: directoryPath,
            directoryItems: directoryItems,
            sortOrder: sortOrder,
            showHiddenFiles: showHiddenFiles,
            openWindow: openWindow
        )
    }

    private func dockPreview() {
        Task {
            _ = await detachCoordinator.dockBack(
                sessionID: session.id,
                currentSelectedFileID: selectedItem.id
            )
        }
    }
}
