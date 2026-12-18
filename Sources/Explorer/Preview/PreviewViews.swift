import SwiftUI
import AppKit
import FileList

struct FilePreviewView: View {
    let hostWindowID: UUID
    let paneID: ExplorerPaneID
    @Binding var showPreview: Bool
    @ObservedObject var chrome: ExplorerPaneChromeState
    @Binding var selection: Set<FileItem.ID>
    let items: [FileItem]
    let directoryPath: String
    let sortOrder: SortOrder
    let showHiddenFiles: Bool
    let autoCalculateDirectorySizes: Bool
    /// 不用 `@ObservedObject`：全局 size/count revision 会拖垮选中切换；仅文件夹预览叶子订阅。
    let metadataOverlay: DirectoryMetadataOverlay
    let onNavigate: (String) -> Void
    let onOpenItem: (FileItem) -> Void
    let onOpenTerminalAtPath: (String) -> Void
    /// 标签宿主已有关闭时隐藏折叠/关闭，并强制展开内容。
    var showsCollapseAndClose: Bool = true
    /// 不用 `@ObservedObject`：仅跟踪 placement，避免其它 revision 重绘预览内容。
    private let detachCoordinator = PreviewDetachCoordinator.shared
    @State private var detachPlacement: PreviewPlacement = PreviewDetachCoordinator.shared.placement
    /// 对账短暂清空 selection 时保留上一份非空选中，避免预览树被拆掉。
    @State private var lastNonEmptySelection: Set<FileItem.ID> = []

    private var resolvedSelection: Set<FileItem.ID> {
        if selection.isEmpty {
            return lastNonEmptySelection
        }
        return selection
    }

    private var selectedItem: FileItem? {
        primaryPreviewItem(from: resolvedSelection)
    }

    @ObservedObject private var aiURLPreview = AIURLPreviewController.shared

    var body: some View {
        ZStack {
            Group {
                if let selectedItem {
                    if detachPlacement.showsPlaceholder(forSelectedFileID: selectedItem.id),
                       case .detached(let sessionID, _) = detachPlacement,
                       let session = PreviewSessionStore.shared.session(for: sessionID) {
                        PreviewPlaceholderView(
                            fileName: session.previewContentItem?.name ?? selectedItem.name,
                            onFocus: { detachCoordinator.focusDetachedWindow() },
                            onDockBack: {
                                Task {
                                    _ = await detachCoordinator.dockBack(
                                        sessionID: sessionID,
                                        currentSelectedFileID: selectedItem.id
                                    )
                                }
                            }
                        )
                        .focusedValue(\.previewDetachCommands, PreviewDetachCommands(
                            canDetach: false,
                            canDock: true,
                            dockPreview: {
                                Task {
                                    _ = await detachCoordinator.dockBack(
                                        sessionID: sessionID,
                                        currentSelectedFileID: selectedItem.id
                                    )
                                }
                            }
                        ))
                    } else {
                        // 故意不加 `.id(selectedItem.id)`：复用宿主与 PreviewSession，避免每次点击拆建预览树拖慢列表。
                        FilePreviewSessionHost(
                            hostWindowID: hostWindowID,
                            paneID: paneID,
                            selectedItem: selectedItem,
                            showPreview: $showPreview,
                            chrome: chrome,
                            directoryPath: directoryPath,
                            directoryItems: items,
                            sortOrder: sortOrder,
                            showHiddenFiles: showHiddenFiles,
                            autoCalculateDirectorySizes: autoCalculateDirectorySizes,
                            metadataOverlay: metadataOverlay,
                            onNavigate: onNavigate,
                            onOpenItem: onOpenItem,
                            onOpenTerminalAtPath: onOpenTerminalAtPath,
                            showsCollapseAndClose: showsCollapseAndClose,
                            detachCoordinator: detachCoordinator
                        )
                    }
                } else {
                    FilePreviewEmptyChrome(
                        showPreview: $showPreview,
                        chrome: chrome,
                        showsCollapseAndClose: showsCollapseAndClose
                    )
                }
            }

            if aiURLPreview.isActive {
                AIURLPreviewPanel()
                    .transition(.opacity)
            }
        }
        .onReceive(detachCoordinator.$placement) { detachPlacement = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .contentSearchRevealMatch)) { notification in
            guard let request = ContentSearchRevealNotification.request(from: notification),
                  request.hostWindowID == hostWindowID else { return }
            if !selection.isEmpty {
                lastNonEmptySelection = selection
            }
        }
        .onAppear {
            detachPlacement = detachCoordinator.placement
            if !selection.isEmpty {
                lastNonEmptySelection = selection
            }
        }
        .onChange(of: directoryPath) { _ in
            lastNonEmptySelection = selection
            // 换目录时退出 AI 网页遮罩，恢复文件预览。
            dismissAIURLPreviewIfNeeded()
        }
        .onChange(of: selection) { newSelection in
            handleSelectionChange(to: newSelection)
        }
    }

    /// AI `open` 网页会盖在文件预览上；用户再点文件/换目录时必须收起，否则会一直只见网页。
    private func dismissAIURLPreviewIfNeeded() {
        guard aiURLPreview.isActive else { return }
        aiURLPreview.dismiss()
    }

    /// 列表顺序下的首个真实选中项，保证多选扩展时预览主文件稳定。
    private func primaryPreviewItem(from ids: Set<FileItem.ID>) -> FileItem? {
        guard !ids.isEmpty else { return nil }
        for item in items where ids.contains(item.id) && !item.isParentDirectoryEntry {
            return item
        }
        return FileItem.resolveSelection(ids: ids, from: items)
            .first { !$0.isParentDirectoryEntry }
    }

    private func handleSelectionChange(to newSelection: Set<FileItem.ID>) {
        // 失去 key 后对账会短暂 `selection.removeAll()`；保留 lastNonEmpty，避免预览被拆掉。
        if newSelection.isEmpty {
            return
        }
        let previousSelection = lastNonEmptySelection
        lastNonEmptySelection = newSelection

        // 用户点了文件：收起 AI 网页遮罩，让底下的文件预览重新可见。
        dismissAIURLPreviewIfNeeded()

        // 未保存文本编辑：确认后再接受新选中（拒绝则写回列表选中）。
        guard PreviewSessionStore.shared.inlineSessionWithUnsavedTextEdits(
            hostWindowID: hostWindowID,
            paneID: paneID
        ) != nil else {
            return
        }
        Task { @MainActor in
            if let session = PreviewSessionStore.shared.inlineSessionWithUnsavedTextEdits(
                hostWindowID: hostWindowID,
                paneID: paneID
            ) {
                guard await session.confirmDiscardTextEditsIfNeeded() else {
                    selection = previousSelection
                    lastNonEmptySelection = previousSelection
                    return
                }
            }
        }
    }
}

private struct FilePreviewEmptyChrome: View {
    @Binding var showPreview: Bool
    @ObservedObject var chrome: ExplorerPaneChromeState
    var showsCollapseAndClose: Bool = true

    private var isEffectivelyCollapsed: Bool {
        showsCollapseAndClose && chrome.isPreviewContentCollapsed
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: RightPanelChromeMetrics.spacing) {
                if showsCollapseAndClose {
                    Button {
                        chrome.isPreviewContentCollapsed.toggle()
                    } label: {
                        Image(systemName: chrome.isPreviewContentCollapsed ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .frame(width: RightPanelChromeMetrics.iconButtonWidth, height: PanelTopBarMetrics.contentHeight)
                    .contentShape(Rectangle())
                    .instantHoverTooltip(chrome.isPreviewContentCollapsed ? L10n.Preview.expand : L10n.Preview.collapse)
                    .layoutPriority(8)
                }

                Text(L10n.Preview.title)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(0)

                if showsCollapseAndClose {
                    Button {
                        showPreview = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .frame(width: RightPanelChromeMetrics.iconButtonWidth, height: PanelTopBarMetrics.contentHeight)
                    .contentShape(Rectangle())
                    .instantHoverTooltip(L10n.Preview.close)
                    .layoutPriority(10)
                }
            }
            .frame(height: PanelTopBarMetrics.contentHeight)
            .frame(maxWidth: .infinity)
            .clipped()
            .padding(.horizontal, RightPanelChromeMetrics.horizontalPadding)
            .padding(.vertical, PanelTopBarMetrics.verticalPadding)

            Divider()
            if !isEffectivelyCollapsed {
                Text(L10n.Preview.emptyState)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
