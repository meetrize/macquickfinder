import FileList
import SwiftUI

// MARK: - Right panel visibility gate（叶子订 store，ContentView 根不订）

/// 根据选中决定是否挂载右栏。
///
/// 不用 `@ObservedObject`：选中变化时只在「有无真实选中」布尔翻转时改 `@State`，
/// 避免连点文件时反复拆建整棵右栏。
struct ExplorerRightPanelVisibilityLane<Content: View>: View {
    let sessionStore: ExplorerWindowSessionStore
    @ObservedObject var chrome: ExplorerPaneChromeState
    let rightPanelMode: RightPanelMode
    let items: [FileItem]
    @ViewBuilder var content: (_ hasRealSelection: Bool) -> Content

    @State private var hasRealSelection = false

    var body: some View {
        Group {
            if chrome.isRightPanelEffectivelyVisible(
                hasSelection: hasRealSelection,
                rightPanelMode: rightPanelMode
            ) {
                content(hasRealSelection)
            }
        }
        .onAppear { refreshHasRealSelection() }
        .onChange(of: items.map(\.id)) { _ in
            refreshHasRealSelection()
        }
        .onReceive(sessionStore.$selectionEpoch) { _ in
            refreshHasRealSelection()
        }
    }

    private func refreshHasRealSelection() {
        let next = sessionStore.hasRealSelection(in: items)
        if next != hasRealSelection {
            hasRealSelection = next
        }
    }
}

// MARK: - FileList external selection sync

/// 外部 Reveal / 清空选中等写 store 后，把 AppKit 表格对账到新选中。
/// 点选路径：AppKit 已高亮 → commit store → 本 lane 触发 sync，控制器见 pending 匹配则立刻返回。
struct ExplorerFileListExternalSelectionSyncLane: View {
    let sessionStore: ExplorerWindowSessionStore
    let secondarySelectionStore: ExplorerWindowSessionStore

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onReceive(sessionStore.$selectionEpoch) { _ in
                syncSelectedTabLists()
            }
            .onReceive(secondarySelectionStore.$selectionEpoch) { _ in
                syncSelectedTabLists()
            }
    }

    private func syncSelectedTabLists() {
        // 外部 Reveal / 选中变更：对账并滚入可视区。点选路径有 pending 早退，不会误拉滚动。
        FileListFocusRegistry.forEachSelectedTabTable { $0.syncSelectionToTable(scrollIntoView: true) }
        FileListFocusRegistry.forEachSelectedTabThumbnail { $0.syncSelectionToCollection() }
    }
}

// MARK: - Preview selection lane（Phase C）

/// 右栏预览只消费防抖后的选中；主文件未变时不改 `@State`，避免拆建预览树。
struct ExplorerPreviewSelectionLane<Content: View>: View {
    let sessionStore: ExplorerWindowSessionStore
    let secondarySelectionStore: ExplorerWindowSessionStore
    let useSecondary: Bool
    let items: [FileItem]
    /// 目录路径 + listing 世代；仅换目录时对齐预览，避免 comment/size 刷新触发 `items.map` 风暴。
    let listingToken: String
    let hostWindowID: UUID
    @ViewBuilder var content: (Binding<Set<FileItem.ID>>) -> Content

    @State private var previewSelection: Set<FileItem.ID> = []
    @State private var commitWorkItem: DispatchWorkItem?
    @State private var lastPrimaryID: FileItem.ID?

    private var activeStore: ExplorerWindowSessionStore {
        useSecondary ? secondarySelectionStore : sessionStore
    }

    var body: some View {
        content(
            Binding(
                get: { previewSelection },
                set: { newValue in
                    activeStore.commitSelection(newValue)
                    previewSelection = newValue
                    lastPrimaryID = primaryPreviewID(from: newValue)
                }
            )
        )
        .onAppear {
            let initial = activeStore.selection
            previewSelection = initial
            lastPrimaryID = primaryPreviewID(from: initial)
        }
        .onDisappear {
            commitWorkItem?.cancel()
            commitWorkItem = nil
        }
        .onChange(of: useSecondary) { _ in
            flushSelection(activeStore.selection)
        }
        .onChange(of: listingToken) { _ in
            // 换目录 listing 后按当前 store 对齐，避免粘住旧文件。
            flushSelection(activeStore.selection)
        }
        .onReceive(sessionStore.$selectionEpoch) { _ in
            guard !useSecondary else { return }
            handleIncoming(sessionStore.selection)
        }
        .onReceive(secondarySelectionStore.$selectionEpoch) { _ in
            guard useSecondary else { return }
            handleIncoming(secondarySelectionStore.selection)
        }
        .onReceive(NotificationCenter.default.publisher(for: .contentSearchRevealMatch)) { notification in
            guard let request = ContentSearchRevealNotification.request(from: notification),
                  request.hostWindowID == hostWindowID else { return }
            flushSelection(activeStore.selection)
        }
    }

    private func primaryPreviewID(from ids: Set<FileItem.ID>) -> FileItem.ID? {
        for item in items where ids.contains(item.id) && !item.isParentDirectoryEntry {
            return item.id
        }
        return FileItem.resolveSelection(ids: ids, from: items)
            .first { !$0.isParentDirectoryEntry }?
            .id
    }

    private func flushSelection(_ ids: Set<FileItem.ID>) {
        commitWorkItem?.cancel()
        commitWorkItem = nil
        previewSelection = ids
        lastPrimaryID = primaryPreviewID(from: ids)
    }

    private func handleIncoming(_ newSelection: Set<FileItem.ID>) {
        guard newSelection != previewSelection else { return }
        // 对账清空时保留预览，避免内联 session 被拆掉。
        if newSelection.isEmpty {
            return
        }
        let nextPrimary = primaryPreviewID(from: newSelection)
        if nextPrimary == lastPrimaryID {
            // 多选扩展：主文件未变，立刻同步集合但不触发预览内容切换。
            previewSelection = newSelection
            return
        }
        // 预览目标必须与列表选中同步。重内容加载的让步在 FileContentView / applyLoadPayload，
        // 不要在这里防抖或等指针空闲——否则会固定显示上一次文件。
        flushSelection(newSelection)
    }
}

// MARK: - Output panel selection context

/// 底部停靠区按需解析选中；选中变化只更新本叶子 `@State`，不刷 ContentView。
struct ExplorerOutputSelectionLane: View {
    let sessionStore: ExplorerWindowSessionStore
    let secondarySelectionStore: ExplorerWindowSessionStore
    @ObservedObject var layout: ExplorerWindowLayoutState
    @ObservedObject var gitStatusStore: GitStatusStore
    let hostWindowID: UUID
    var useSecondarySelection: Bool
    var secondaryItems: [FileItem]
    let primaryItems: [FileItem]
    let cwd: String
    let sortOrder: SortOrder
    let showHiddenFiles: Bool
    let autoCalculateDirectorySizes: Bool
    let directoryMetadataOverlay: DirectoryMetadataOverlay
    let containerHeight: CGFloat
    let maxPanelHeight: CGFloat
    let onNavigateToDirectory: (String) -> Void
    let onOpenItem: (FileItem) -> Void
    let onOpenTerminalAtPath: (String) -> Void
    let onRevealGitPath: (String) -> Void

    @State private var resolvedSelection: Set<FileItem.ID> = []
    @State private var resolvedItems: [FileItem] = []

    private var paneID: ExplorerPaneID {
        useSecondarySelection ? .secondary : .primary
    }

    private var activeChrome: ExplorerPaneChromeState {
        layout.chrome(for: paneID)
    }

    private var activeSessionStore: ExplorerWindowSessionStore {
        useSecondarySelection ? secondarySelectionStore : sessionStore
    }

    var body: some View {
        BottomDockHostView(
            layout: layout,
            chrome: activeChrome,
            gitStatusStore: gitStatusStore,
            hostWindowID: hostWindowID,
            paneID: paneID,
            selection: selectionBinding,
            items: resolvedItems,
            cwd: cwd,
            sortOrder: sortOrder,
            showHiddenFiles: showHiddenFiles,
            autoCalculateDirectorySizes: autoCalculateDirectorySizes,
            directoryMetadataOverlay: directoryMetadataOverlay,
            executionContext: OutputExecutionContext(
                cwd: cwd,
                selectedItems: FileItem.resolveSelection(
                    ids: resolvedSelection,
                    from: resolvedItems
                ),
                showHiddenFiles: showHiddenFiles
            ),
            containerHeight: containerHeight,
            maxPanelHeight: maxPanelHeight,
            onNavigateToDirectory: onNavigateToDirectory,
            onOpenItem: onOpenItem,
            onOpenTerminalAtPath: onOpenTerminalAtPath,
            onRevealGitPath: onRevealGitPath
        )
        .onAppear { refreshResolved() }
        .onChange(of: useSecondarySelection) { _ in refreshResolved() }
        .onChange(of: cwd) { _ in refreshResolved() }
        .onChange(of: primaryItems.map(\.id)) { _ in
            guard !useSecondarySelection else { return }
            refreshResolved()
        }
        .onChange(of: secondaryItems.map(\.id)) { _ in
            guard useSecondarySelection else { return }
            refreshResolved()
        }
        .onReceive(sessionStore.$selectionEpoch) { _ in
            guard !useSecondarySelection else { return }
            refreshResolved()
        }
        .onReceive(secondarySelectionStore.$selectionEpoch) { _ in
            guard useSecondarySelection else { return }
            refreshResolved()
        }
    }

    /// 预览等面板写回选中时走 session store，再同步本地缓存。
    private var selectionBinding: Binding<Set<FileItem.ID>> {
        Binding(
            get: { resolvedSelection },
            set: { newValue in
                resolvedSelection = newValue
                activeSessionStore.commitSelection(newValue)
            }
        )
    }

    private func refreshResolved() {
        if useSecondarySelection {
            resolvedSelection = secondarySelectionStore.selection
            resolvedItems = secondaryItems
        } else {
            resolvedSelection = sessionStore.selection
            resolvedItems = primaryItems
        }
    }
}

// MARK: - Active selection binding（主/副栏）

/// 选中变化的副作用（Git / 右栏 reveal）放在叶子，避免 ContentView.onChange(selection)。
struct ExplorerSelectionSideEffectsLane: View {
    let sessionStore: ExplorerWindowSessionStore
    var secondarySelectionStore: ExplorerWindowSessionStore?
    let onSelectionChanged: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onReceive(sessionStore.$selectionEpoch) { _ in
                onSelectionChanged()
            }
            .background(secondaryEpochListener)
    }

    @ViewBuilder
    private var secondaryEpochListener: some View {
        if let secondarySelectionStore {
            Color.clear
                .onReceive(secondarySelectionStore.$selectionEpoch) { _ in
                    onSelectionChanged()
                }
        }
    }
}

/// 双栏时在叶子内切换主 store / 副栏 selection，ContentView 根不读 selection。
struct ExplorerActiveSelectionBindingLane<Content: View>: View {
    let sessionStore: ExplorerWindowSessionStore
    let secondarySelectionStore: ExplorerWindowSessionStore
    let useSecondary: Bool
    @ViewBuilder var content: (Binding<Set<FileItem.ID>>) -> Content

    var body: some View {
        content(
            Binding(
                get: {
                    useSecondary ? secondarySelectionStore.selection : sessionStore.selection
                },
                set: { newValue in
                    if useSecondary {
                        secondarySelectionStore.commitSelection(newValue)
                    } else {
                        sessionStore.commitSelection(newValue)
                    }
                }
            )
        )
        // 注意：本 lane 不再 `@ObservedObject` 订 store；调用方若需随选中刷新，
        // 应改用 `ExplorerPreviewSelectionLane`（防抖）或自行 onReceive。
    }
}
