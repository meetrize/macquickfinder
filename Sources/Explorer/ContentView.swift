import SwiftUI
import AppKit
import FileList

extension ExternalNavigationTarget {
    init(request: ExternalFolderOpenCenter.OpenRequest) {
        self.init(
            directoryPath: request.directoryPath,
            selectionPath: request.selectionPath
        )
    }
}

extension ContentView {
    /// 侧栏等 AppKit 宿主改 `path` 时 SwiftUI `onChange` 可能不触发，须显式加载列表。
    func navigateToDirectory(_ targetPath: String) {
        if isSecondaryPaneActive {
            secondaryPane.navigateToDirectory(targetPath)
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            syncSecondaryFSEvents()
            return
        }
        selection = []
        if path != targetPath {
            // 与 onChange(path) 同源：升到祖先时预置选中；onChange 若随后触发会因 pending 已有而跳过。
            if pendingExternalSelectionPath == nil,
               !TrashLoader.isTrashPath(path),
               let child = ParentAscentSelection.childToSelect(from: path, to: targetPath) {
                pendingExternalSelectionPath = child
                scheduleExternalSelectionRetry()
            }
            path = targetPath
        }
        loadItems()
    }

    func applyExternalNavigationTarget(_ target: ExternalNavigationTarget) {
        pendingExternalSelectionPath = target.selectionPath.map {
            ExternalSelectionPathMatcher.standardizedPath($0)
        }
        let targetDirectory = ExternalSelectionPathMatcher.standardizedPath(target.directoryPath)
        let currentDirectory = ExternalSelectionPathMatcher.standardizedPath(path)
        if currentDirectory == targetDirectory {
            if applyExternalSelectionImmediatelyIfPossible() {
                scheduleExternalSelectionRetry()
                return
            }
            if isLoading {
                scheduleExternalSelectionRetry()
                return
            }
            loadItems()
            scheduleExternalSelectionRetry()
        } else {
            path = target.directoryPath
            if !isLoading {
                loadItems()
            }
            scheduleExternalSelectionRetry()
        }
    }

    /// 目录列表已就绪时直接选中，避免重复 `loadItems`。
    @discardableResult
    private func applyExternalSelectionImmediatelyIfPossible() -> Bool {
        guard let selectionPath = pendingExternalSelectionPath else {
            return !items.isEmpty && !isLoading
        }
        // items 已有内容时即可选中；isLoading 可能仍为 true（注释 enrichment 等），
        // 旧逻辑会卡在 WAIT，同目录二次 Reveal 表现为「定位失败」。
        guard !items.isEmpty else {
            ExternalOpenDiagnostic.logRaw(
                "selection WAIT path=\(selectionPath) items=0 loading=\(isLoading) dir=\(path)"
            )
            return false
        }
        guard let item = ExternalSelectionPathMatcher.matchingItem(in: items, selectionPath: selectionPath) else {
            let sample = items.prefix(5).map(\.name).joined(separator: ",")
            ExternalOpenDiagnostic.logRaw(
                "selection MISS want=\(selectionPath) dir=\(path) items=\(items.count) sample=[\(sample)]"
            )
            return false
        }
        selection = [item.id]
        pendingExternalSelectionPath = nil
        fileListFocusToken &+= 1
        ExternalOpenDiagnostic.logRaw(
            "selection HIT name=\(item.name) id=\(item.id) dir=\(path)"
        )
        return true
    }

    /// Reveal 选中常早于目录枚举完成；延长重试覆盖慢盘/大目录。
    func scheduleExternalSelectionRetry() {
        guard pendingExternalSelectionPath != nil else { return }
        let delays: [TimeInterval] = [0.05, 0.15, 0.35, 0.8, 1.5, 3.0, 5.0, 8.0]
        ExternalOpenDiagnostic.logRaw(
            "selection retry scheduled want=\(pendingExternalSelectionPath ?? "nil") dir=\(path)"
        )
        for delay in delays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                _ = self.applyExternalSelectionImmediatelyIfPossible()
            }
        }
    }

    func applyPendingExternalSelectionIfNeeded(loadedItems: [FileItem], for directoryPath: String) {
        let loadedDirectory = ExternalSelectionPathMatcher.standardizedPath(directoryPath)
        let currentDirectory = ExternalSelectionPathMatcher.standardizedPath(path)
        guard loadedDirectory == currentDirectory else {
            ExternalOpenDiagnostic.logRaw(
                "selection skip loadedDirMismatch loaded=\(loadedDirectory) current=\(currentDirectory)"
            )
            return
        }
        guard let pendingExternalSelectionPath else { return }
        guard let item = ExternalSelectionPathMatcher.matchingItem(
            in: loadedItems,
            selectionPath: pendingExternalSelectionPath
        ) else {
            let sample = loadedItems.prefix(5).map(\.name).joined(separator: ",")
            ExternalOpenDiagnostic.logRaw(
                "selection MISS-on-load want=\(pendingExternalSelectionPath) items=\(loadedItems.count) sample=[\(sample)]"
            )
            return
        }
        self.pendingExternalSelectionPath = nil
        selection = [item.id]
        fileListFocusToken &+= 1
        ExternalOpenDiagnostic.logRaw(
            "selection HIT-on-load name=\(item.name) id=\(item.id) items=\(loadedItems.count)"
        )
        // 不在这里 bump focusToken：由 applyLoadedListing 统一处理，避免抢在选中同步前 reload。
        // 上面已 bump：Reveal 场景需要立刻可见选中。
    }

    func refreshListingItem(at filePath: String) {
        let standardizedPath = ExternalSelectionPathMatcher.standardizedPath(filePath)
        let parentDirectory = ExternalSelectionPathMatcher.standardizedPath(
            (standardizedPath as NSString).deletingLastPathComponent
        )
        guard ExternalSelectionPathMatcher.standardizedPath(path) == parentDirectory else { return }

        let listingOptions = DirectoryListingOptions.forPath(path)
        guard let refreshed = try? DirectoryListingIncrementalUpdate.loadFileItems(
            at: [URL(fileURLWithPath: standardizedPath)],
            showHiddenFiles: showHiddenFiles,
            options: listingOptions
        ).first else {
            // 文件已删除/移走：从列表剔除，避免元数据刷新路径留下幽灵行。
            let removed = Set(
                items
                    .map(\.id)
                    .filter {
                        DirectoryListingPathNormalization.canonicalPath($0) ==
                            DirectoryListingPathNormalization.canonicalPath(standardizedPath)
                    }
            )
            guard !removed.isEmpty else { return }
            items = DirectoryListingIncrementalUpdate.merge(
                adding: [],
                removing: removed,
                into: items,
                sort: FileListPreferencesStore.shared.sort
            )
            sessionStore.subtractFromSelection(removed)
            return
        }

        guard items.contains(where: {
            DirectoryListingPathNormalization.canonicalPath($0.id) ==
                DirectoryListingPathNormalization.canonicalPath(refreshed.id)
        }) else { return }
        items = DirectoryListingIncrementalUpdate.merge(
            adding: [refreshed],
            removing: [],
            into: items,
            sort: FileListPreferencesStore.shared.sort
        )
    }

    func restoreSelectionAfterListingLoad(
        _ preservedSelection: Set<FileItem.ID>,
        loadedItems: [FileItem],
        shouldPreserve: Bool
    ) {
        guard shouldPreserve else { return }
        selection = ListingSelectionRestorer.restoredIDs(
            preserved: preservedSelection,
            loadedItems: loadedItems
        )
    }

    func applyPendingInlineRenameIfNeeded(loadedItems: [FileItem], for directoryPath: String) {
        guard directoryPath == path else { return }
        guard let renamePath = pendingInlineRenamePath else { return }
        guard loadedItems.contains(where: { $0.id == renamePath }) else { return }
        pendingInlineRenamePath = nil
        selection = [renamePath]
        switch fileListViewMode {
        case .list:
            FileListFocusRegistry.activeTable?.scheduleRenameAfterListingUpdate(itemID: renamePath)
        case .thumbnail:
            FileListFocusRegistry.activeThumbnail?.scheduleRenameAfterListingUpdate(itemID: renamePath)
        }
    }

    private func applyPendingExternalNavigationForNewTab(_ navigation: ExplorerWindowTabCenter.PendingMainTabNavigation) {
        didConsumeLaunchNavigation = true
        pendingExternalSelectionPath = navigation.selectionPath.map {
            ExternalSelectionPathMatcher.standardizedPath($0)
        }
        if let snapshot = navigation.itemsSnapshot, !snapshot.isEmpty, pathMatchesNewTabTarget(navigation.path) {
            items = snapshot
        }
        if path != navigation.path {
            path = navigation.path
            if !isLoading {
                loadItems()
            }
            scheduleExternalSelectionRetry()
            return
        }
        if items.isEmpty {
            if !applyExternalSelectionImmediatelyIfPossible(), !isLoading {
                loadItems()
            }
            scheduleExternalSelectionRetry()
            return
        }
        _ = applyExternalSelectionImmediatelyIfPossible()
        scheduleExternalSelectionRetry()
        scheduleSilentListingReconcileAfterSnapshot()
    }

    private func pathMatchesNewTabTarget(_ targetPath: String) -> Bool {
        ExternalSelectionPathMatcher.standardizedPath(path)
            == ExternalSelectionPathMatcher.standardizedPath(targetPath)
    }

    private func scheduleSilentListingReconcileAfterSnapshot() {
        let appearedPath = path
        DispatchQueue.main.async {
            guard path == appearedPath else { return }
            loadItems(clearingSelection: false, showsLoadingIndicator: false)
        }
    }

    func applyExternalOpenRequestIfNeeded() {
        guard windowSceneKind == .main || windowSceneKind == .folder else { return }
        guard let hostWindow else { return }
        guard externalFolderOpenCenter.pendingDeliveryMatches(window: hostWindow) else { return }
        guard let pending = externalFolderOpenCenter.peekPendingRequest() else { return }

        let targetDir = ExternalSelectionPathMatcher.standardizedPath(pending.directoryPath)
        let myDir = ExternalSelectionPathMatcher.standardizedPath(path)
        let pathMatches = myDir == targetDir
        let isSelectedTab = hostWindow.tabGroup?.selectedWindow === hostWindow
            || hostWindow.tabGroup == nil
            || hostWindow.tabGroup?.windows.count == 1
        let isKey = hostWindow.isKeyWindow

        // 同组内已有标签显示 targetDir 时，只让该标签消费，避免错误标签被改路径。
        // 不跨组查找：单窗口模式下背后独立窗显示同目录时，仍应由前台选中标签原地导航。
        if !pathMatches,
           let owner = ExplorerWindowTabCenter.shared.windowShowingDirectory(
            targetDir,
            inTabGroupOf: hostWindow
           ),
           owner !== hostWindow {
            return
        }

        // 限定投递窗：目录匹配 / 选中标签 / key 均可。
        guard pathMatches || isSelectedTab || isKey else { return }

        guard let request = externalFolderOpenCenter.consumePendingRequest() else { return }
        didConsumeLaunchNavigation = true
        ExternalOpenDiagnostic.logRaw(
            "ContentView apply external selection dir=\(request.directoryPath) item=\(request.selectionPath ?? "nil")"
        )
        applyExternalNavigationTarget(ExternalNavigationTarget(request: request))
    }

    /// 是否由本窗接管进程级目录会话（FSEvents / 元数据 / Git 监视）。
    var ownsSharedDirectorySession: Bool {
        if let hostWindow {
            return hostWindow.isKeyWindow
        }
        return !ExplorerWindowTabCenter.shared.hasRegisteredWindows
    }

    /// 当前是否为应处理 listing / 元数据 / 通知的活动浏览标签（多标签时仅选中标签）。
    var isActiveExplorerTab: Bool {
        guard let hostWindow else {
            return !ExplorerWindowTabCenter.shared.hasRegisteredWindows
        }
        return FileListFocusRegistry.isSelectedTabWindow(hostWindow)
    }

    /// 标签切换为 key 时：先让系统画出新标签内容，再在下一 runloop 接管共享目录监视。
    /// 快速连点多个标签时只让最终 key 窗执行（generation 作废中间调度）。
    func scheduleClaimSharedDirectorySessionIfNeeded() {
        claimSessionGeneration &+= 1
        let generation = claimSessionGeneration
        DispatchQueue.main.async {
            guard generation == claimSessionGeneration else { return }
            guard hostWindow?.isKeyWindow == true else { return }
            claimSharedDirectorySessionIfNeeded()
        }
    }

    /// 标签切换为 key 时接管共享目录监视；若曾失去 key，则按 mtime 门闩决定是否静默对账。
    /// 首帧只重绑 FSEvents；Git / 目录尺寸 / 磁盘对账放到下一 runloop，避免切标签卡顿与误拖。
    func claimSharedDirectorySessionIfNeeded() {
        guard ownsSharedDirectorySession else { return }
        guard !isLoading, !items.isEmpty else { return }
        let folderPaths = items.filter(\.isDirectory).map(\.id)
        updateDirectoryFSEventsMonitoring(
            directoryPath: path,
            folderPaths: folderPaths,
            showHiddenFiles: showHiddenFiles
        )

        let generation = claimSessionGeneration
        DispatchQueue.main.async {
            guard generation == claimSessionGeneration else { return }
            guard ownsSharedDirectorySession else { return }
            updateGitWorkspaceFSEventsMonitoring(for: path)
            rescheduleDirectorySizesIfNeeded()
            guard needsListingReconcileOnClaim else { return }
            needsListingReconcileOnClaim = false
            let cachedMTimeTask = listingDirectoryMTimeAtResign
            listingDirectoryMTimeAtResign = nil
            let secondsSinceResign = listingDirectoryResignedAt.map { Date().timeIntervalSince($0) }
            listingDirectoryResignedAt = nil
            let directoryPath = path
            Task {
                let metadata = await Task.detached(priority: .utility) {
                    let isNetwork = DirectoryListingOptions.forPath(directoryPath).lightweightMetadata
                    let mtime = isNetwork ? nil : DirectoryMetadataCache.directoryMTime(path: directoryPath)
                    return (isNetwork, mtime)
                }.value
                let cachedMTime = metadata.0 ? nil : await cachedMTimeTask?.value
                guard generation == claimSessionGeneration, ownsSharedDirectorySession,
                      path == directoryPath else { return }
                guard TabListingReconcilePolicy.shouldReconcileListingOnClaim(
                    cachedMTime: cachedMTime,
                    currentMTime: metadata.1,
                    isNetwork: metadata.0,
                    secondsSinceResign: secondsSinceResign
                ) else { return }
                loadItems(
                    clearingSelection: false,
                    showsLoadingIndicator: false,
                    preservesMetadataSession: true
                )
            }
        }
    }

    func noteDirectorySessionResigned() {
        // 作废尚未执行的 claim，避免失焦窗抢回 FSEvents。
        claimSessionGeneration &+= 1
        needsListingReconcileOnClaim = true
        let directoryPath = path
        listingDirectoryMTimeAtResign = Task.detached(priority: .utility) {
            DirectoryMetadataCache.directoryMTime(path: directoryPath)
        }
        listingDirectoryResignedAt = Date()
    }

    private func applyLaunchNavigation(_ request: ExternalFolderOpenCenter.OpenRequest) {
        pendingExternalSelectionPath = request.selectionPath.map {
            ExternalSelectionPathMatcher.standardizedPath($0)
        }
        let directory = request.directoryPath
        let sameDir = ExternalSelectionPathMatcher.standardizedPath(path)
            == ExternalSelectionPathMatcher.standardizedPath(directory)
        if !sameDir {
            path = directory
        }
        // 冷启动 onAppear 里改 path 不一定触发 onChange；显式加载，选中等列表就绪后再做。
        if !applyExternalSelectionImmediatelyIfPossible(), !isLoading {
            loadItems()
        }
        scheduleExternalSelectionRetry()
    }
}
struct ContentView: View {
    private let initialPath: String?
    private let initialSelectionPath: String?
    private let windowSceneKind: ExplorerWindowSceneKind

    @Environment(\.interfaceLanguageRevision) private var languageRevision
    @Environment(\.openWindow) private var openWindow
    @StateObject private var layout = ExplorerWindowLayoutState()
    @StateObject private var gitStatusStore = GitStatusStore()
    @AppStorage("blankDoubleClickAction")
    private var blankDoubleClickActionRaw = BlankDoubleClickAction.navigateToParent.rawValue
    @AppStorage(AppPreferences.Preview.doubleClickAction)
    private var previewDoubleClickActionRaw = PreviewDoubleClickAction.defaultValue.rawValue
    @State private var path: String
    @State private var items: [FileItem] = []
    /// 选中走 session store；ContentView 用 Holder 持有，避免 `@StateObject`/`@Published` 一点文件整树重建。
    @State private var sessionHolder = ExplorerWindowSessionHolder()
    @State private var sortOrder: SortOrder = .nameAscending
    private let fileListPreferences = FileListPreferencesStore.shared
    private let directoryMetadataOverlay = DirectoryMetadataOverlay.shared
    @State private var isSyncingSortFromPreferences = false
    @State private var isLoading = false
    @State private var pendingListingReloadAfterLoad = false
    @State private var needsListingReconcileOnClaim = false
    /// resignKey 时目录 contentModificationDate；切回时与当前 mtime 比较以跳过无谓对账。
    @State private var listingDirectoryMTimeAtResign: Task<Date?, Never>?
    /// resignKey 时刻；网络卷宽限期内跳过全量对账，减轻多标签连点卡顿。
    @State private var listingDirectoryResignedAt: Date?
    /// 推迟 claim 的世代令牌：连点标签时只让最终 key 窗执行。
    @State private var claimSessionGeneration: UInt = 0
    @State private var searchText = ""
    @State private var quickSearchText = ""
    @State private var isQuickSearchVisible = false
    @State private var fileListFocusToken: UInt = 0
    @State private var showHiddenFiles = false
    @State private var loadGeneration: UInt = 0
    @State private var listingLoadTask: Task<[FileItem], Error>?
    @State private var pathNavigation = PathNavigationHistory()
    @State private var isApplyingHistoryNavigation = false
    @State private var lastRecordedPath: String?
    @AppStorage(AppPreferences.Directory.autoCalculateDirectorySizes) private var autoCalculateDirectorySizes = false
    @AppStorage(AppPreferences.Directory.useIconPreview) private var useIconPreview = false
    @AppStorage(AppPreferences.Preview.hoverPreviewEnabled) private var hoverPreviewEnabled = false
    @State private var livePreviewPanelWidth: CGFloat = 320
    @State private var activeBarField: BarTextFieldID?
    @State private var previewHostWindowID = UUID()
    @State private var hostWindow: NSWindow?
    @State private var isFileListRenaming = false
    @State private var isPathBarTextMode = false
    @State private var liveLeftPanelDragWidth: CGFloat?
    @StateObject private var externalFolderOpenCenter = ExternalFolderOpenCenter.shared
    /// 不使用 `@ObservedObject`：工具栏草稿拖拽不应重绘整个 ContentView。
    /// 工具栏/自定义面板/右键菜单各自观察 store。
    private let toolbarStore = ToolbarCustomizationStore.shared
    /// 不直接 `@ObservedObject` TabCenter：revision 变化会重绘整棵 ContentView，新建标签时整窗闪一下。
    /// 也不 `@ObservedObject` DetachCoordinator：placement/revision 变化会重绘所有标签的整棵 ContentView。
    private let detachCoordinator = PreviewDetachCoordinator.shared
    @State private var explorerTabBarState = ExplorerTabBarState.unavailable
    @State private var pendingExternalSelectionPath: String?
    @State private var pendingInlineRenamePath: String?
    @State private var showConnectServerSheet = false
    @State private var transientNoticeMessage: String?
    @State private var isOutputPanelEditing = false
    /// 右键菜单构建时按需读取，不订阅全局粘贴板变更以免整树刷新。
    private let pasteboardAvailability = PasteboardPasteAvailability.shared
    @StateObject private var operationRecorder = OperationRecorder()
    @State private var operationRecordingCloseGuard = OperationRecordingWindowCloseGuard()
    @State private var operationRecordingReview: OperationRecordingReviewContext?
    @State private var showDiscardRecordingConfirm = false
    @State private var lastHandledOpenRequestGeneration: UInt = 0
    @State private var didConsumeLaunchNavigation = false
    @State private var isCommandPalettePresented = false
    @State private var commandPaletteSession: CommandPaletteSession?
    @StateObject private var contentSearchSession = DirectoryContentSearchSession()
    @AppStorage(AppPreferences.Search.mode) private var searchModeRaw = DirectorySearchMode.filename.rawValue
    @State private var contentQuery = ""
    @State private var isContentSearchFilterExpanded = false
    /// 主场景新建标签时在 init 已写入目标路径，避免先落到首页再跳转。
    private let bootstrappedFromPendingNewTab: Bool
    /// 已用源标签列表快照填过首屏；首帧后再静默对账。
    private let bootstrappedWithListingSnapshot: Bool
    /// 新建标签首帧先占位右侧栏，下一帧再挂预览/片段/Git，缩短可交互时间。
    @State private var deferHeavyRightPanels: Bool
    /// auto 模式从「无选中」变为「有选中」时先让列表高亮上屏，下一帧再挂预览树。
    @State private var deferRightPanelForSelectionReveal = false
    /// 上一帧右栏是否已生效可见；用于识别「刚因选中弹出」。
    @State private var lastRightPanelEffectivelyVisible = false
    /// 世代内拒绝 restored 时，hostWindow 可能尚未挂上，挂上后立刻关闭。
    @State private var closeWhenHostWindowAppears = false
    /// 无参 main 壳延后判决中：先隐藏，等 odoc/Reveal 抑制或收养为「+」。
    @State private var isDeferredOrphanDecision = false
    @StateObject private var secondaryPane = ExplorerPaneState(
        id: .secondary,
        path: FileManager.default.homeDirectoryForCurrentUser.path
    )
    @State private var activePaneID: ExplorerPaneID = .primary
    @State private var liveDualPaneSplitRatio: Double = 0.5
    private let secondaryFSEventsBridge = SecondaryPaneFSEventsBridge()

    init(
        initialPath: String? = nil,
        initialSelectionPath: String? = nil,
        windowSceneKind: ExplorerWindowSceneKind = .main
    ) {
        self.initialPath = initialPath
        self.initialSelectionPath = initialSelectionPath
        self.windowSceneKind = windowSceneKind

        let pendingTab = ExplorerWindowTabCenter.shared.peekPendingNewTabNavigation()
        let snapshot = pendingTab?.itemsSnapshot

        if let initialPath {
            _path = State(initialValue: initialPath)
            let matchedSnapshot: [FileItem]? = {
                guard let pendingTab, let snapshot, !snapshot.isEmpty else { return nil }
                let pending = ExternalSelectionPathMatcher.standardizedPath(pendingTab.path)
                let initial = ExternalSelectionPathMatcher.standardizedPath(initialPath)
                return pending == initial ? snapshot : nil
            }()
            if let matchedSnapshot {
                _items = State(initialValue: matchedSnapshot)
                bootstrappedFromPendingNewTab = true
                bootstrappedWithListingSnapshot = true
                _deferHeavyRightPanels = State(initialValue: true)
            } else {
                bootstrappedFromPendingNewTab = false
                bootstrappedWithListingSnapshot = false
                _deferHeavyRightPanels = State(initialValue: false)
            }
        } else if windowSceneKind == .main, let pendingTab {
            _path = State(initialValue: pendingTab.path)
            _pendingExternalSelectionPath = State(
                initialValue: pendingTab.selectionPath.map {
                    ExternalSelectionPathMatcher.standardizedPath($0)
                }
            )
            if let snapshot, !snapshot.isEmpty {
                _items = State(initialValue: snapshot)
                bootstrappedWithListingSnapshot = true
            } else {
                bootstrappedWithListingSnapshot = false
            }
            bootstrappedFromPendingNewTab = true
            _deferHeavyRightPanels = State(initialValue: true)
        } else {
            _path = State(initialValue: FileManager.default.homeDirectoryForCurrentUser.path)
            bootstrappedFromPendingNewTab = false
            bootstrappedWithListingSnapshot = false
            _deferHeavyRightPanels = State(initialValue: false)
        }
    }
    
    private let leftPanelConstants = LeftPanelLayoutConstants()
    
    private var isTextFieldEditing: Bool {
        activeBarField != nil || isFileListRenaming
    }

    /// 菜单/文本编辑监视用；输出面板编辑态经 `$isActive` 同步到本地 State。
    private var isAnyTextFieldEditing: Bool {
        isTextFieldEditing || isOutputPanelEditing
    }
    
    private var fileListViewMode: FileListViewMode {
        layout.fileListViewMode
    }

    /// 动作 / 非 body 路径读取选中；**禁止**在 `body` 里依赖此属性驱动大块 UI（改走 SelectionLane）。
    private var selection: Set<FileItem.ID> {
        get { sessionHolder.store.selection }
        nonmutating set { sessionHolder.store.commitSelection(newValue) }
    }

    private var sessionStore: ExplorerWindowSessionStore { sessionHolder.store }

    /// 真实选中（排除 `..` 父目录虚拟项）；auto 模式下决定右侧面板是否生效。
    /// 内容搜索可选中当前列表外的子文件，也必须算真实选中，否则右侧栏不会弹出。
    private var hasRealSelection: Bool {
        if isSecondaryPaneActive {
            return secondaryPane.hasRealSelection
        }
        return sessionStore.hasRealSelection(in: items)
    }

    private var isDualPaneActive: Bool { layout.isDualPaneEnabled }

    private var isSecondaryPaneActive: Bool {
        isDualPaneActive && activePaneID == .secondary
    }

    /// 侧栏 / 预览 / 工具栏跟随的活动栏路径。
    private var activeBrowsePath: String {
        isSecondaryPaneActive ? secondaryPane.path : path
    }

    private var activeBrowseItems: [FileItem] {
        isSecondaryPaneActive ? secondaryPane.items : items
    }

    private var activeBrowseSelection: Set<FileItem.ID> {
        isSecondaryPaneActive ? secondaryPane.selection : selection
    }

    private var thumbnailCellSize: CGFloat {
        layout.thumbnailCellSizeValue
    }

    private var currentDirectoryTitle: String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "MeoFind" }
        let url = URL(fileURLWithPath: trimmed)
        let name = url.lastPathComponent
        return name.isEmpty ? url.path : name
    }
    
    private var fileListTableItems: [FileItem] {
        let showParent = FileItem.canNavigateUp(from: path) && searchText.isEmpty
        if showParent {
            return [FileItem.parentDirectoryEntry()] + filteredItems
        }
        return filteredItems
    }
    
    private let minPreviewPanelWidth: CGFloat = 200
    private let minMainPanelWidth: CGFloat = 360
    
    private var leftPanelMode: LeftPanelMode { layout.leftPanelMode }
    
    private var leftPanelLastVisibleMode: LeftPanelVisibleMode { layout.leftPanelLastVisibleMode }
    
    private var leftPanelSidebarWidth: CGFloat { layout.leftPanelSidebarWidthValue }
    
    private var leftPanelVisibleWidth: CGFloat {
        layout.leftPanelVisibleWidth
    }
    
    /// 拖拽过程中面板宽度跟随鼠标；松手后回退到 `leftPanelVisibleWidth`。
    private var leftPanelDisplayWidth: CGFloat {
        if let live = liveLeftPanelDragWidth {
            switch leftPanelMode {
            case .sidebar:
                return leftPanelConstants.clampedSidebarWidth(live)
            case .rail:
                return leftPanelConstants.railDisplayWidth(liveDragWidth: live)
            case .hidden:
                return 0
            }
        }
        return leftPanelVisibleWidth
    }
    
    private func handleLeftPanelDrag(delta: CGFloat) {
        let baseWidth = liveLeftPanelDragWidth ?? leftPanelDisplayWidth
        let proposed = baseWidth + delta
        liveLeftPanelDragWidth = proposed
        layout.applyLeftPanelDrag(proposedWidth: proposed, baseWidth: baseWidth)
        if layout.leftPanelMode == .hidden {
            // 拖入隐藏后 divider 会被移出视图，mouseUp 可能到不了；清掉 live 宽度避免再次显示时用脏值。
            liveLeftPanelDragWidth = nil
        }
    }
    
    private func handleLeftPanelDragEnded() {
        liveLeftPanelDragWidth = nil
    }
    
    private func toggleLeftPanelVisibility() {
        liveLeftPanelDragWidth = nil
        layout.toggleLeftPanelVisibility()
    }
    
    private func restoredLaunchPath() -> String {
        ExplorerWindowLayoutState.restoredLastOpenedPath()
    }
    
    var body: some View {
        let _ = languageRevision
        GeometryReader { outer in
            let containerHeight = outer.size.height
            let containerWidth = outer.size.width
            let maxPreviewWidth = max(
                minPreviewPanelWidth,
                containerWidth - minMainPanelWidth
            )
            let outputMaxHeight = OutputPanelMetrics.maxPanelHeight(forContainerHeight: containerHeight)

            HStack(spacing: 0) {
                if leftPanelMode != .hidden {
                    Group {
                        Group {
                            switch leftPanelMode {
                            case .sidebar:
                                SidebarView(
                                    path: activePathBinding,
                                    onNavigateToDirectory: navigateToDirectory,
                                    onItemsChanged: {
                                        reloadActivePaneListing()
                                    },
                                    onReload: {
                                        reloadActivePaneListing()
                                    }
                                )
                            case .rail:
                                SidebarRailView(
                                    path: activePathBinding,
                                    onNavigateToDirectory: navigateToDirectory,
                                    onItemsChanged: {
                                        reloadActivePaneListing()
                                    },
                                    onReload: {
                                        reloadActivePaneListing()
                                    }
                                )
                            case .hidden:
                                EmptyView()
                            }
                        }
                        .frame(width: leftPanelDisplayWidth)
                        .frame(maxHeight: .infinity)

                        LeadingResizeDivider(
                            onResize: handleLeftPanelDrag(delta:),
                            onDragEnded: handleLeftPanelDragEnded
                        )
                        .horizontalResizeDividerChrome()
                    }
                    .animation(nil, value: liveLeftPanelDragWidth)
                }

                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        explorerMainBrowserArea

                        // 右栏显隐 / 预览选中均在叶子订阅；hasReal 未翻转时不拆建右栏。
                        ExplorerRightPanelVisibilityLane(
                            sessionStore: sessionStore,
                            secondarySelectionStore: secondaryPane.selectionStore,
                            layout: layout,
                            useSecondarySelection: isSecondaryPaneActive,
                            primaryItems: items,
                            secondaryItems: secondaryPane.items
                        ) { hasSelection in
                            if deferHeavyRightPanels || deferRightPanelForSelectionReveal {
                                Color.clear
                                    .frame(width: livePreviewPanelWidth)
                                    .frame(maxHeight: .infinity)
                            } else {
                                ExplorerPreviewSelectionLane(
                                    sessionStore: sessionStore,
                                    secondarySelectionStore: secondaryPane.selectionStore,
                                    useSecondary: isSecondaryPaneActive,
                                    items: activeBrowseItems,
                                    hostWindowID: previewHostWindowID
                                ) { selectionBinding in
                                    explorerRightPanelColumn(
                                        maxPreviewWidth: maxPreviewWidth,
                                        selection: selectionBinding,
                                        hasSelection: hasSelection
                                    )
                                }
                            }
                        }
                    }
                    .animation(nil, value: livePreviewPanelWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .onAppear {
                        livePreviewPanelWidth = clampPreviewWidth(
                            CGFloat(layout.previewPanelWidth),
                            maxWidth: maxPreviewWidth
                        )
                    }
                    .onChange(of: containerWidth) { newWidth in
                        let maxPreview = max(minPreviewPanelWidth, newWidth - minMainPanelWidth)
                        let clamped = clampPreviewWidth(livePreviewPanelWidth, maxWidth: maxPreview)
                        if clamped != livePreviewPanelWidth {
                            livePreviewPanelWidth = clamped
                            layout.previewPanelWidth = Double(clamped)
                        }
                    }

                    ExplorerOutputSelectionLane(
                        sessionStore: sessionStore,
                        secondarySelectionStore: secondaryPane.selectionStore,
                        layout: layout,
                        useSecondarySelection: isSecondaryPaneActive,
                        secondaryItems: secondaryPane.items,
                        primaryItems: activeBrowseItems,
                        cwd: activeBrowsePath,
                        showHiddenFiles: showHiddenFiles,
                        containerHeight: containerHeight,
                        maxPanelHeight: outputMaxHeight,
                        onNavigateToDirectory: navigateToDirectory
                    )
                    .zIndex(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: outer.size.width, height: outer.size.height)
            .background(
                CommandPalettePreviewCommandCapture(hostWindowID: previewHostWindowID)
            )
            .overlay(alignment: .top) {
                PanelToolbarBottomSeparatorOverlay()
                    .frame(height: PanelSeparatorStyle.toolbarSeparatorMaskHeight)
                    .allowsHitTesting(false)
            }
            .focusedValue(\.textFieldEditing, isAnyTextFieldEditing)
            .background(TextEditingKeyMonitor(isActive: isAnyTextFieldEditing))
        }
        .background(WindowKeyLayoutTracker(layout: layout).frame(width: 0, height: 0).accessibilityHidden(true))
        .background(
            HostWindowReader(
                window: $hostWindow,
                onWindowAttached: { window in
                    // 必须先于 configure/merge：否则 odoc 壳会先并进标签栏再被关 → 闪一下。
                    guard ExplorerWindowTabCenter.shared.attemptTabMerge(for: window) else { return }
                    ExplorerWindowTabCenter.shared.configureExplorerWindow(window)
                }
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        )
        .onChange(of: hostWindow) { window in
            guard let window else {
                PreviewHostWindowRegistry.shared.unregister(hostWindowID: previewHostWindowID)
                operationRecordingCloseGuard.detach()
                return
            }
            if isDeferredOrphanDecision {
                // 延后判决期间不要 register/home 路径，避免污染会话或抢 Reveal。
                window.alphaValue = 0
                window.orderOut(nil)
                return
            }
            if closeWhenHostWindowAppears {
                closeWhenHostWindowAppears = false
                if ExplorerWindowTabCenter.shared.shouldCloseAsSurplusRestoredWindow(window) {
                    ExplorerWindowTabCenter.shared.closeSurplusWindow(
                        window,
                        reason: "rejected-restored-host"
                    )
                    return
                }
                ExternalOpenDiagnostic.logRaw(
                    "ContentView cancel rejected-restored — window is primary/rebuild path=\(ExplorerWindowTabCenter.shared.path(for: window) ?? "nil")"
                )
                // 重建：沿用已登记路径，避免再走 restored 把目录打成 lastOpened。
                if let registered = ExplorerWindowTabCenter.shared.path(for: window), !registered.isEmpty {
                    path = registered
                } else if path.isEmpty {
                    path = restoredLaunchPath()
                    loadItems()
                }
                // fall through to normal host attach
            }
            guard ExplorerWindowTabCenter.shared.attemptTabMerge(for: window) else { return }
            ExplorerWindowTabCenter.shared.configureExplorerWindow(window)
            guard ExplorerWindowTabCenter.shared.noteWindowAppearedDuringProgrammaticTabGeneration(
                window,
                path: path
            ) else {
                return
            }
            if let navigation = ExplorerWindowTabCenter.shared.consumeInitialNavigationForNewTab(in: window) {
                applyPendingExternalNavigationForNewTab(navigation)
            } else {
                scheduleExternalSelectionRetry()
            }
            ExplorerWindowTabCenter.shared.registerWindow(window, path: path, sceneKind: windowSceneKind)
            // Reveal 合并中禁止走 ⌘N 拆窗；否则会把新标签拆成同路径独立窗口。
            if !ExplorerWindowTabCenter.shared.shouldIgnoreSystemNewWindowForTab {
                ExplorerWindowTabCenter.shared.handleExplorerWindowDidAppear(window)
            }
            PreviewHostWindowRegistry.shared.register(hostWindowID: previewHostWindowID, window: window)
            // onAppear 时常尚无 hostWindow；在此 register 后才宣告会话就绪，供外部 Reveal 温启动。
            externalFolderOpenCenter.markSessionEstablished()
            syncExplorerTabBarState()
            if window.isKeyWindow {
                applyExternalOpenRequestIfNeeded()
                scheduleClaimSharedDirectorySessionIfNeeded()
            }
            _ = applyExternalSelectionImmediatelyIfPossible()
            OperationRecordingHub.register(operationRecorder)
            operationRecordingCloseGuard.attach(
                to: window,
                recorder: operationRecorder,
                onStopAndGenerate: { steps, cwd in
                    presentOperationRecordingReview(
                        steps: steps,
                        recordingCWD: cwd.isEmpty ? path : cwd
                    )
                }
            )
        }
        .background(
            ExplorerTabBarRevisionObserver(hostWindow: hostWindow, state: $explorerTabBarState)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
        .onChange(of: path) { newPath in
            guard let hostWindow else { return }
            ExplorerWindowTabCenter.shared.registerWindow(hostWindow, path: newPath, sceneKind: windowSceneKind)
            scheduleGitRefreshIfPanelVisible(cwd: newPath)
            updateGitWorkspaceFSEventsMonitoring()
        }
        .onChange(of: layout.showGit) { isVisible in
            if isVisible {
                scheduleGitRefreshIfPanelVisible(cwd: path)
            } else {
                gitStatusStore.cancelScheduledRefresh()
            }
            updateGitWorkspaceFSEventsMonitoring()
        }
        .background(
            ExplorerSelectionSideEffectsLane(sessionStore: sessionStore) {
                DispatchQueue.main.async {
                    scheduleDeferredRightPanelRevealIfNeeded()
                    scheduleGitRefreshIfPanelVisible(cwd: path)
                    updateGitWorkspaceFSEventsMonitoring()
                }
            }
        )
        .background(
            ExplorerFileListExternalSelectionSyncLane(
                sessionStore: sessionStore,
                secondarySelectionStore: secondaryPane.selectionStore
            )
        )
        .onReceive(secondaryPane.selectionStore.$selectionEpoch) { _ in
            scheduleDeferredRightPanelRevealIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitWorkingTreeMayHaveChanged)) { notification in
            guard isActiveExplorerTab else { return }
            guard layout.effectiveRightPanelVisibility(hasSelection: hasRealSelection).showGit else { return }
            guard let changedPath = notification.userInfo?[GitWorkingTreeRefreshCenter.pathUserInfoKey] as? String,
                  let currentRoot = GitRepositoryDetector.findRepoRoot(from: path),
                  let changedRoot = GitRepositoryDetector.findRepoRoot(from: changedPath),
                  GitRepositoryDetector.rootsEqual(currentRoot, changedRoot) else { return }
            gitStatusStore.scheduleRefresh(cwd: path)
        }
        .onReceive(NotificationCenter.default.publisher(for: .directoryListingItemDidChange)) { notification in
            guard isActiveExplorerTab else { return }
            guard let changedPath = notification.userInfo?[DirectoryListingItemRefreshCenter.pathUserInfoKey] as? String else {
                return
            }
            refreshListingItem(at: changedPath)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            guard let keyWindow = notification.object as? NSWindow,
                  keyWindow == hostWindow else { return }
            OperationRecordingHub.register(operationRecorder)
            // 先亮出右栏占位，下一帧再挂重面板，避免切标签首帧被预览/Git 拖住。
            if deferHeavyRightPanels {
                DispatchQueue.main.async {
                    guard hostWindow?.isKeyWindow == true else { return }
                    deferHeavyRightPanels = false
                }
            }
            scheduleClaimSharedDirectorySessionIfNeeded()
            PreviewSessionStore.shared.reloadSuspendedInlineSessions(forHostWindowID: previewHostWindowID)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            guard let resigned = notification.object as? NSWindow,
                  resigned == hostWindow else { return }
            noteDirectorySessionResigned()
            // 切走标签时释放内联预览已解码内容，降低多标签内存与主线程压力。
            PreviewSessionStore.shared.suspendInlineLoadedContent(forHostWindowID: previewHostWindowID)
            // 无未保存预览编辑时卸掉右侧重面板，避免 N 个标签同时挂预览树。
            if PreviewSessionStore.shared.inlineSessionWithUnsavedTextEdits(hostWindowID: previewHostWindowID) == nil {
                deferHeavyRightPanels = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard let closingWindow = notification.object as? NSWindow,
                  closingWindow == hostWindow else { return }
            listingLoadTask?.cancel()
            listingLoadTask = nil
            secondaryFSEventsBridge.stop()
            contentSearchSession.cancel()
            PreviewHostWindowRegistry.shared.unregister(hostWindowID: previewHostWindowID)
            PreviewDetachCoordinator.shared.onHostWindowWillClose(hostWindowID: previewHostWindowID)
        }
        .background(
            BarFieldOutsideClickHandler(
                activeField: $activeBarField,
                isPathBarTextMode: $isPathBarTextMode,
                tableItems: fileListTableItems
            )
        )
        .onAppear {
            toolbarStore.loadIfNeeded()
            lastRightPanelEffectivelyVisible = layout.isRightPanelEffectivelyVisible(
                hasSelection: hasRealSelection
            )

            if let mapped = fileListPreferences.sort.explorerSortOrder {
                sortOrder = mapped
            }
            
            // 初始化时做一次自愈：持久化宽度可能越界。
            layout.healLeftPanelSidebarWidth()
            if let initialPath {
                path = initialPath
                pendingExternalSelectionPath = initialSelectionPath.map {
                    ExternalSelectionPathMatcher.standardizedPath($0)
                }
                ExternalOpenDiagnostic.logRaw(
                    "ContentView bootstrap=initial path=\(initialPath) selection=\(initialSelectionPath ?? "nil")"
                )
                if bootstrappedWithListingSnapshot, !items.isEmpty {
                    didConsumeLaunchNavigation = true
                    scheduleSilentListingReconcileAfterSnapshot()
                } else {
                    loadItems()
                }
                scheduleExternalSelectionRetry()
            } else if windowSceneKind == .main {
                if didConsumeLaunchNavigation {
                    if items.isEmpty, !isLoading {
                        loadItems()
                    } else if bootstrappedWithListingSnapshot, !items.isEmpty {
                        scheduleSilentListingReconcileAfterSnapshot()
                    }
                } else if let pendingTab = ExplorerWindowTabCenter.shared.peekPendingNewTabNavigation() {
                    // 新建标签：直接落到目标目录，避免先加载首页再跳转。
                    didConsumeLaunchNavigation = true
                    ExternalOpenDiagnostic.logRaw(
                        "ContentView bootstrap=pending path=\(pendingTab.path)"
                    )
                    applyPendingExternalNavigationForNewTab(pendingTab)
                } else if bootstrappedFromPendingNewTab {
                    // merge 可能已清掉 pending；路径/选中已在 init 预填。
                    didConsumeLaunchNavigation = true
                    ExternalOpenDiagnostic.logRaw(
                        "ContentView bootstrap=bootstrapped-pending path=\(path)"
                    )
                    if items.isEmpty {
                        if !applyExternalSelectionImmediatelyIfPossible(), !isLoading {
                            loadItems()
                        }
                    } else {
                        _ = applyExternalSelectionImmediatelyIfPossible()
                        scheduleSilentListingReconcileAfterSnapshot()
                    }
                    scheduleExternalSelectionRetry()
                } else if let launchRequest = externalFolderOpenCenter.consumePendingRequest() {
                    didConsumeLaunchNavigation = true
                    applyLaunchNavigation(launchRequest)
                    ExternalOpenDiagnostic.logRaw("ContentView bootstrap=launch path=\(path)")
                } else if ExplorerWindowTabCenter.shared.shouldRejectSurplusRestoredMainWindow()
                    || ExplorerWindowTabCenter.shared.shouldRejectRestoredLaunchBootstrap() {
                    // odoc 壳常比 application(open:) 更早到。立刻 adopt 会抢 pending、破坏微信 Reveal。
                    // 延后判决：抑制期内 → 关壳；否则再尝试收养为系统「+」。
                    ExternalOpenDiagnostic.logRaw(
                        "ContentView bootstrap=deferred-orphan-decision scene=\(windowSceneKind) surplus=\(ExplorerWindowTabCenter.shared.shouldRejectSurplusRestoredMainWindow()) session=\(externalFolderOpenCenter.isSessionEstablished) registered=\(ExplorerWindowTabCenter.shared.hasRegisteredWindows)"
                    )
                    ExternalOpenDiagnostic.logWindowSnapshot("deferred-orphan-main")
                    didConsumeLaunchNavigation = true
                    scheduleDeferredOrphanMainWindowDecision()
                } else {
                    path = restoredLaunchPath()
                    loadItems()
                    ExternalOpenDiagnostic.logRaw(
                        "ContentView bootstrap=restored path=\(path) session=\(externalFolderOpenCenter.isSessionEstablished) registered=\(ExplorerWindowTabCenter.shared.hasRegisteredWindows)"
                    )
                    ExternalOpenDiagnostic.logWindowSnapshot("bootstrap-restored-main")
                }
            } else if let pendingTab = ExplorerWindowTabCenter.shared.peekPendingNewTabNavigation() {
                didConsumeLaunchNavigation = true
                ExternalOpenDiagnostic.logRaw(
                    "ContentView bootstrap=pending-folder path=\(pendingTab.path)"
                )
                applyPendingExternalNavigationForNewTab(pendingTab)
            } else if ExplorerWindowTabCenter.shared.shouldRejectRestoredLaunchBootstrap()
                || ExplorerWindowTabCenter.shared.shouldRejectSurplusRestoredMainWindow() {
                // Reveal 后选中的常是 folder 标签；系统「+」会抛无 path 的 folder 壳。
                // 与 main 一样延后收养，勿直接 rejected（否则只有 ⌘T 开出的 main 标签「+」才可用）。
                ExternalOpenDiagnostic.logRaw(
                    "ContentView bootstrap=deferred-orphan-decision scene=folder surplus=\(ExplorerWindowTabCenter.shared.shouldRejectSurplusRestoredMainWindow()) session=\(externalFolderOpenCenter.isSessionEstablished) registered=\(ExplorerWindowTabCenter.shared.hasRegisteredWindows)"
                )
                ExternalOpenDiagnostic.logWindowSnapshot("deferred-orphan-folder")
                didConsumeLaunchNavigation = true
                scheduleDeferredOrphanMainWindowDecision()
            } else {
                path = restoredLaunchPath()
                loadItems()
                ExternalOpenDiagnostic.logRaw("ContentView bootstrap=restored-folder path=\(path)")
            }
            lastRecordedPath = path
            syncExplorerTabBarState()
            lastHandledOpenRequestGeneration = externalFolderOpenCenter.openRequestGeneration
            // 必须先 register path 再 markSessionEstablished：否则外部 Reveal 温启动分支
            // 会因 path==nil 误判「目录不同」而 openNewTab，冷启动叠出第二标签。
            var keepWindow = true
            // 延后收养中：不要 noteWindowAppeared（世代内会把「+」壳当 surplus 关掉）。
            if isDeferredOrphanDecision {
                keepWindow = false
            } else if let hostWindow {
                keepWindow = ExplorerWindowTabCenter.shared.noteWindowAppearedDuringProgrammaticTabGeneration(
                    hostWindow,
                    path: path
                )
                if keepWindow {
                    ExplorerWindowTabCenter.shared.registerWindow(
                        hostWindow,
                        path: path,
                        sceneKind: windowSceneKind
                    )
                    externalFolderOpenCenter.markSessionEstablished()
                }
            }
            // 非首屏关键：延后到下一帧，让标签合并与目录列表先动起来。
            let appearedPath = path
            let shouldRevealRightPanels = deferHeavyRightPanels
            let shouldRecordPath = keepWindow
            DispatchQueue.main.async {
                if shouldRecordPath {
                    layout.recordLastOpenedPath(appearedPath)
                }
                scheduleGitRefreshIfPanelVisible(cwd: appearedPath)
                if shouldRevealRightPanels {
                    deferHeavyRightPanels = false
                }
            }
        }
        .onDisappear {
            OperationRecordingHub.unregister(operationRecorder)
            operationRecordingCloseGuard.detach()
            // 标签页切走/窗口关闭时停止后台全文扫描，避免旧搜索继续占 CPU 与内存。
            contentSearchSession.cancelInFlightSearch()
        }
        .onReceive(externalFolderOpenCenter.$openRequestGeneration) { generation in
            guard generation > lastHandledOpenRequestGeneration else { return }
            lastHandledOpenRequestGeneration = generation
            applyExternalOpenRequestIfNeeded()
        }
        .onReceive(OutputPanelTextEditingCenter.shared.$isActive) { isActive in
            isOutputPanelEditing = isActive
        }
        .onChange(of: isLoading) { loading in
            guard !loading else { return }
            _ = applyExternalSelectionImmediatelyIfPossible()
        }
        .onReceive(
            fileListPreferences.$preferences
                .map { $0.columns.visible.contains(.comment) }
                .removeDuplicates()
        ) { isVisible in
            guard isVisible else { return }
            scheduleFinderCommentEnrichment(for: items, generation: loadGeneration)
        }
        .connectServerSheet(
            isPresented: $showConnectServerSheet,
            hostWindow: hostWindow
        ) { mountURL in
            NetworkVolumePrewarmer.touchPath(mountURL.path)
            path = mountURL.path
            ConnectServerCenter.shared.requestDevicesRefresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .commandPaletteToggleRequested)) { _ in
            guard hostWindow == NSApp.keyWindow else { return }
            toggleCommandPalette()
        }
        .sheet(item: $operationRecordingReview) { context in
            OperationRecordingReviewSheet(context: context) { snippet in
                SnippetStore.shared.add(snippet)
                layout.showSnippets = true
                showTransientNotice(L10n.OperationRecording.snippetSaved(snippet.name))
            }
        }
        .confirmationDialog(
            L10n.OperationRecording.discardConfirmTitle,
            isPresented: $showDiscardRecordingConfirm,
            titleVisibility: .visible
        ) {
            Button(L10n.OperationRecording.bannerDiscard, role: .destructive) {
                discardOperationRecording()
            }
            Button(L10n.Action.cancel, role: .cancel) {}
        } message: {
            Text(L10n.OperationRecording.discardConfirmMessage)
        }
        .onChange(of: path) { newPath in
            FileOperations.cancelActivePaste()
            let wasHistoryNavigation = isApplyingHistoryNavigation
            if let oldPath = lastRecordedPath, oldPath != newPath, !wasHistoryNavigation {
                var history = pathNavigation
                history.recordNavigation(from: oldPath, to: newPath)
                pathNavigation = history
            }
            // 升到祖先目录时，选中通向旧路径的那一层子目录（复用 Reveal 选中管道）。
            // 已有显式 pending（外部 Reveal 等）不覆盖；离开废纸篓不定位 .Trash。
            if pendingExternalSelectionPath == nil,
               let oldPath = lastRecordedPath,
               !TrashLoader.isTrashPath(oldPath),
               let child = ParentAscentSelection.childToSelect(from: oldPath, to: newPath) {
                pendingExternalSelectionPath = child
                scheduleExternalSelectionRetry()
            }
            lastRecordedPath = newPath
            if wasHistoryNavigation {
                isApplyingHistoryNavigation = false
            }
            layout.recordLastOpenedPath(newPath)
            resetContentSearchForPathChange()
            loadItems()
        }
        .onChange(of: contentQuery) { newValue in
            contentSearchSession.query = newValue
            // 结果区挂载/列表刷新可能抢走焦点；IME 空格上屏后需保持搜索框可继续输入。
            restoreToolbarSearchFocusIfNeeded()
        }
        .onChange(of: searchText) { _ in
            restoreToolbarSearchFocusIfNeeded()
        }
        .onChange(of: shouldShowContentSearchResults) { showing in
            guard showing else { return }
            restoreToolbarSearchFocusIfNeeded()
        }
        .onChange(of: searchModeRaw) { _ in
            handleDirectorySearchModeChange()
        }
        .onChange(of: showHiddenFiles) { _ in
            syncContentSearchContext()
            if layout.isDualPaneEnabled {
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
            }
        }
        .onChange(of: secondaryPane.path) { newPath in
            guard layout.isDualPaneEnabled else { return }
            layout.dualPaneSecondaryPath = newPath
            syncSecondaryFSEvents()
        }
        .onChange(of: layout.isDualPaneEnabled) { enabled in
            if enabled {
                syncSecondaryFSEvents()
            } else {
                secondaryFSEventsBridge.stop()
            }
        }
        .onAppear {
            loadPersistedContentSearchFilter()
            syncContentSearchContext()
            contentSearchSession.resumeSearchIfNeeded()
            liveDualPaneSplitRatio = layout.dualPaneSplitRatio
            if layout.isDualPaneEnabled {
                let remembered = layout.dualPaneSecondaryPath
                DispatchQueue.main.async {
                    self.prepareSecondaryPaneAfterEnter(
                        rememberedPath: remembered,
                        fallbackPath: self.path,
                        showHiddenFiles: self.showHiddenFiles
                    )
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .findInFolderRequested)) { _ in
            focusFindInFolder()
        }
        .onChange(of: contentSearchSession.filter) { filter in
            persistContentSearchFilter(filter)
        }
        .onChange(of: autoCalculateDirectorySizes) { enabled in
            handleAutoCalculateDirectorySizesChanged(enabled)
        }
        .onChange(of: sortOrder) { newOrder in
            guard !isSyncingSortFromPreferences else { return }
            fileListPreferences.updateSort(FileListSortState(sortOrder: newOrder))
        }
        .onReceive(fileListPreferences.$preferences.map(\.sort).removeDuplicates()) { newSort in
            guard let mapped = newSort.explorerSortOrder else { return }
            guard mapped != sortOrder else { return }
            isSyncingSortFromPreferences = true
            sortOrder = mapped
            isSyncingSortFromPreferences = false
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { notification in
            guard let volumeURL = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else {
                return
            }
            handleVolumeUnmount(volumePath: volumeURL.path)
        }
        .onReceive(NotificationCenter.default.publisher(for: .explorerTransientNotice)) { notification in
            guard let message = notification.userInfo?["message"] as? String else { return }
            showTransientNotice(message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .archiveOperationCompleted)) { notification in
            guard isActiveExplorerTab else { return }
            guard let paths = notification.userInfo?[ArchiveOperationNotifications.resultPathsKey] as? [String] else {
                return
            }
            let navigateIntoResult = notification.userInfo?[ArchiveOperationNotifications.navigateIntoResultKey] as? Bool ?? false
            handleArchiveOperationCompleted(paths: paths, navigateIntoResult: navigateIntoResult)
        }
        .onReceive(detachCoordinator.$directoryItemsInvalidatedRevision) { _ in
            guard let event = detachCoordinator.lastDirectoryItemsInvalidatedEvent else { return }
            handleDirectoryItemsInvalidatedFromDetachedPreview(event)
        }
        .onReceive(detachCoordinator.$revealInHostRevision) { _ in
            guard let event = detachCoordinator.lastRevealInHostEvent else { return }
            handleRevealInHostFromDetachedPreview(event)
        }
        .overlay(alignment: .bottom) {
            PasteProgressBannerOverlay(transientNoticeMessage: transientNoticeMessage)
        }
        .overlay {
            if isCommandPalettePresented, let commandPaletteSession {
                CommandPaletteOverlay(
                    session: commandPaletteSession,
                    isPresented: $isCommandPalettePresented
                )
            }
        }
        .onChange(of: isCommandPalettePresented) { presented in
            if !presented {
                commandPaletteSession = nil
            }
        }
    }
    
    private var filteredItems: [FileItem] {
        if searchText.isEmpty {
            return items
        }
        return items.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var directorySearchMode: DirectorySearchMode {
        DirectorySearchMode(rawValue: searchModeRaw) ?? .filename
    }

    private var searchModeBinding: Binding<DirectorySearchMode> {
        Binding(
            get: { directorySearchMode },
            set: { searchModeRaw = $0.rawValue }
        )
    }

    private var shouldShowContentSearchResults: Bool {
        directorySearchMode == .content
            && !contentQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func syncContentSearchContext() {
        contentSearchSession.updateSearchContext(
            root: URL(fileURLWithPath: path),
            showHiddenFiles: showHiddenFiles
        )
    }

    private func resetContentSearchForPathChange() {
        contentSearchSession.cancel()
        contentQuery = ""
        syncContentSearchContext()
    }

    private func handleDirectorySearchModeChange() {
        if directorySearchMode == .filename {
            contentQuery = ""
            contentSearchSession.cancel()
            isContentSearchFilterExpanded = false
        } else {
            searchText = ""
            syncContentSearchContext()
        }
    }

    private var isContentSearchActive: Bool {
        shouldShowContentSearchResults
    }

    private func dismissContentSearch() {
        contentSearchSession.cancelInFlightSearch()
        contentQuery = ""
    }

    private func focusFindInFolder() {
        searchModeRaw = DirectorySearchMode.content.rawValue
        activeBarField = .search
    }

    /// 搜索文案变化或内容结果区出现后，把焦点补回顶栏搜索框，避免 IME 空格上屏后无法继续输入。
    private func restoreToolbarSearchFocusIfNeeded() {
        guard activeBarField == .search, let hostWindow else { return }
        DispatchQueue.main.async {
            if BarTextFieldFocusRegistry.currentEditingField(in: hostWindow) == .search {
                return
            }
            BarTextFieldFocusRegistry.focus(.search, in: hostWindow)
        }
    }

    private func handleContentSearchMatchSelected(_ match: ContentSearchMatch) {
        selection = [match.fileURL.path]
        layout.showPreview = true
        let request = ContentSearchRevealRequest(
            hostWindowID: previewHostWindowID,
            fileID: match.fileURL.path,
            lineNumber: match.lineNumber,
            query: contentQuery,
            // 列表里保存的是裁剪片段，跳转必须用原始行内列号。
            matchStartUTF16: match.lineColumnUTF16
        )
        // 等 selection → previewSelection 同步、预览宿主切到目标文件后再发 reveal，
        // 避免通知落在旧文件宿主上被丢弃。
        DispatchQueue.main.async {
            ContentSearchRevealNotification.prepareReveal(request)
        }
    }

    private func handleContentSearchMatchOpen(_ match: ContentSearchMatch) {
        selection = [match.fileURL.path]
        let resolved = FileItem.resolveSelection(ids: [match.fileURL.path], from: items)
        if let item = resolved.first {
            openItemWithDefaultApp(item)
        } else {
            NSWorkspace.shared.open(match.fileURL)
        }
    }

    private func loadPersistedContentSearchFilter() {
        guard let data = UserDefaults.standard.data(forKey: AppPreferences.Search.contentFilterJSON),
              let filter = try? JSONDecoder().decode(ContentSearchFilter.self, from: data) else {
            return
        }
        contentSearchSession.filter = filter
    }

    private func persistContentSearchFilter(_ filter: ContentSearchFilter) {
        guard let data = try? JSONEncoder().encode(filter) else { return }
        UserDefaults.standard.set(data, forKey: AppPreferences.Search.contentFilterJSON)
    }
    
    @ViewBuilder
    private var explorerMainBrowserArea: some View {
        // 始终同一套 HStack + 主栏首位，避免开关双栏时拆掉主栏 FileList 再重建（可卡数百毫秒）。
        GeometryReader { geo in
            let total = max(geo.size.width, 1)
            // 布局只占 1pt 细线，命中区溢出叠在两栏上，避免中间留空隙。
            let dividerVisual = PanelResizeHandleMetrics.visualExtent
            let usable = max(total - dividerVisual, 1)
            let leftWidth = isDualPaneActive
                ? usable * CGFloat(liveDualPaneSplitRatio)
                : total
            HStack(spacing: 0) {
                primaryBrowserColumnChrome
                    .frame(width: leftWidth)
                    .frame(maxHeight: .infinity)

                if isDualPaneActive {
                    DualPaneSplitDivider(
                        splitRatio: $liveDualPaneSplitRatio,
                        containerWidth: usable,
                        onDragEnded: {
                            layout.dualPaneSplitRatio = liveDualPaneSplitRatio
                        },
                        onDoubleClickEqualize: {
                            liveDualPaneSplitRatio = 0.5
                            layout.equalizeDualPaneSplit()
                        }
                    )
                    .dualPaneSplitDividerChrome()

                    secondaryBrowserColumn
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .animation(nil, value: liveDualPaneSplitRatio)
            .animation(nil, value: isDualPaneActive)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            liveDualPaneSplitRatio = layout.dualPaneSplitRatio
        }
        .background(DualPaneTabKeyMonitor(
            isEnabled: isDualPaneActive && !isAnyTextFieldEditing,
            onToggle: toggleActivePane
        ))
    }

    private var primaryBrowserColumnChrome: some View {
        explorerBrowserColumn
            .background(activePaneID == .primary ? Color.accentColor.opacity(0.04) : Color.clear)
            .overlay(alignment: .leading) {
                if isDualPaneActive, activePaneID == .primary {
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(width: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { activePaneID = .primary }
            .contextMenu {
                if isDualPaneActive {
                    ForEach(primaryPaneChromeMenuItems, id: \.id) { item in
                        Button(item.title, action: item.action)
                    }
                }
            }
    }

    private var secondaryBrowserColumn: some View {
        ExplorerBrowserColumnView(
            pane: secondaryPane,
            isActive: activePaneID == .secondary,
            hostWindow: hostWindow,
            showHiddenFiles: showHiddenFiles,
            showPreview: $layout.showPreview,
            viewMode: fileListViewMode,
            thumbnailCellSize: thumbnailCellSize,
            useIconPreview: useIconPreview,
            hoverPreviewEnabled: hoverPreviewEnabled,
            rightPanelPreviewVisible: layout.showPreview,
            rightPanelPreviewURL: nil,
            directoryMetadataOverlay: directoryMetadataOverlay,
            contextActions: secondaryFileContextActions,
            blankMenuActions: secondaryBlankMenuActions,
            pathBarContextActions: pathBarContextActions,
            onActivate: { activePaneID = .secondary },
            onOpenItem: { item, detached in
                openItemInSecondaryPane(item, openInDetachedPreview: detached)
            },
            onBlankDoubleClick: handleSecondaryBlankDoubleClick,
            onItemsChanged: {
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
            },
            onScheduleVisibleDirectorySizes: scheduleVisibleDirectorySizes,
            onScheduleVisibleDirectoryItemCounts: scheduleVisibleDirectoryItemCounts,
            onThumbnailCellSizeChange: { layout.thumbnailCellSizeValue = $0 },
            paneChromeMenu: { secondaryPaneChromeMenuItems }
        )
    }

    @ViewBuilder
    private var explorerBrowserColumn: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                PathBarNavigationButtons(
                    canGoBack: canNavigateBack,
                    canGoForward: canNavigateForward,
                    onBack: {
                        activePaneID = .primary
                        navigateBack()
                    },
                    onForward: {
                        activePaneID = .primary
                        navigateForward()
                    }
                )

                PathBarView(
                    path: $path,
                    activeField: $activeBarField,
                    isTextMode: $isPathBarTextMode,
                    hostWindow: hostWindow,
                    showHiddenFiles: showHiddenFiles,
                    historyEntries: pathNavigation.recentEntries(currentPath: path),
                    onSelectHistory: { target in
                        activePaneID = .primary
                        navigateToHistoryPath(target)
                    },
                    onCommitNavigation: { target in
                        activePaneID = .primary
                        applyExternalNavigationTarget(target)
                    },
                    contextActions: pathBarContextActions
                )

                GitPathBarChip(
                    gitStatusStore: gitStatusStore,
                    showGit: $layout.showGit,
                    cwd: path
                )
            }
            .frame(height: PanelTopBarMetrics.contentHeight)
            .padding(.leading, 0)
            .padding(.trailing, 8)
            .padding(.vertical, PanelTopBarMetrics.verticalPadding)
            .contentShape(Rectangle())
            .onTapGesture { activePaneID = .primary }
            
            Divider()
            
            OperationRecordingBanner(
                recorder: operationRecorder,
                onStopAndGenerate: stopOperationRecordingAndReview,
                onDiscard: { showDiscardRecordingConfirm = true }
            )

            if directorySearchMode == .content, isContentSearchFilterExpanded {
                DirectoryContentSearchFilterBar(
                    session: contentSearchSession,
                    isExpanded: $isContentSearchFilterExpanded
                )
                Divider()
            }

            Group {
                if shouldShowContentSearchResults {
                    DirectoryContentSearchResultsView(
                        session: contentSearchSession,
                        onSelectMatch: { match in
                            handleContentSearchMatchSelected(match)
                        },
                        onOpenMatch: { match in
                            handleContentSearchMatchOpen(match)
                        },
                        onShowPreview: {
                            layout.showPreview = true
                        },
                        onDismiss: dismissContentSearch
                    )
                } else {
                    explorerFileListSection
                }
            }
            .animation(.easeOut(duration: 0.15), value: shouldShowContentSearchResults)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .focusedValue(
            \.windowLayoutCommands,
            WindowLayoutCommands(
                showPreview: layout.showPreview,
                showSnippets: layout.showSnippets,
                showGit: layout.showGit,
                isOutputPanelVisible: layout.isOutputPanelVisible,
                toggleLeftPanel: { layout.toggleLeftPanelVisibility() },
                toggleRightPanel: { layout.toggleRightPanel() },
                togglePreview: { togglePreviewPanel() },
                toggleSnippets: { toggleSnippetsPanel() },
                toggleGit: { layout.toggleGitPanel() },
                toggleOutputPanel: { layout.toggleOutputPanel() }
            )
        )
        .background(BarTextFieldFocusSync(activeField: $activeBarField))
        .navigationTitle(currentDirectoryTitle)
        .modifier(InlineToolbarTitleModifier())
        .modifier(HiddenToolbarChromeSeparatorModifier())
        .modifier(
            ExplorerToolbarCustomizationChrome(
                store: toolbarStore,
                environment: toolbarEnvironment,
                searchContent: {
                    DirectoryContentSearchToolbarSearch(
                        searchMode: searchModeBinding,
                        searchText: $searchText,
                        contentQuery: $contentQuery,
                        activeBarField: $activeBarField,
                        isFilterExpanded: $isContentSearchFilterExpanded
                    )
                }
            )
        )
        .background {
            ToolbarContextMenuInstaller(
                hostWindow: $hostWindow,
                store: toolbarStore,
                onCustomize: {
                    ToolbarCustomizationWindowController.present(
                        store: toolbarStore,
                        environment: toolbarEnvironment,
                        parentWindow: hostWindow
                    )
                },
                onEditOpenApp: { action in
                    ToolbarOpenAppEditorWindowController.present(
                        store: toolbarStore,
                        parentWindow: hostWindow ?? ToolbarCustomizationWindowController.activeWindow,
                        editingAction: action
                    )
                },
                onDeleteOpenApp: { action in
                    toolbarStore.deleteCustomOpenApp(id: action.id)
                },
                onDeleteOpenShortcut: { action in
                    toolbarStore.deleteCustomOpenShortcut(id: action.id)
                },
                onChangeOpenAppIcon: { action in
                    toolbarStore.changeCustomOpenAppIcon(id: action.id)
                },
                onChangeOpenShortcutIcon: { action in
                    toolbarStore.changeCustomOpenShortcutIcon(id: action.id)
                },
                onResetOpenAppIcon: { action in
                    toolbarStore.clearCustomOpenAppIcon(id: action.id)
                },
                onResetOpenShortcutIcon: { action in
                    toolbarStore.clearCustomOpenShortcutIcon(id: action.id)
                }
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onChange(of: activeBarField) { field in
            guard let field, let hostWindow else { return }
            // 已在编辑时勿再抢焦点，否则会拆掉 field editor 并打断中文 IME。
            if BarTextFieldFocusRegistry.currentEditingField(in: hostWindow) == field {
                return
            }
            BarTextFieldFocusRegistry.focus(field, in: hostWindow)
        }
        .background {
            Button(L10n.Search.focus) {
                activeBarField = .search
            }
            .keyboardShortcut("f", modifiers: .command)
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            Button(L10n.Search.findInFolder) {
                focusFindInFolder()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            Button(L10n.Pathbar.back) {
                navigateBack()
            }
            .keyboardShortcut("[", modifiers: .command)
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .disabled(!canNavigateBack)

            Button(L10n.Pathbar.forward) {
                navigateForward()
            }
            .keyboardShortcut("]", modifiers: .command)
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .disabled(!canNavigateForward)

            Button(L10n.Toolbar.showAllTabs) {
                showAllExplorerTabs()
            }
            .keyboardShortcut(ExplorerKeyboardShortcuts.showAllTabs)
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            Button(L10n.Toolbar.newWindow) {
                openNewExplorerWindow()
            }
            .keyboardShortcut(ExplorerKeyboardShortcuts.newWindow)
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            ContentViewLocalShortcutMonitors(
                isBarOrRenameEditing: isTextFieldEditing,
                onNewWindow: { openNewExplorerWindow() },
                onNewTab: { openNewExplorerTab() },
                onCopyPaths: {
                    let selected = selectedItems
                    guard !selected.isEmpty else { return }
                    FileOperations.copyPaths(selected)
                }
            )

            Button(L10n.CommandPalette.menuTitle) {
                toggleCommandPalette()
            }
            .keyboardShortcut(ExplorerKeyboardShortcuts.commandPalette)
            .labelsHidden()
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    private func toggleCommandPalette() {
        if isCommandPalettePresented {
            withAnimation(.easeOut(duration: 0.15)) {
                isCommandPalettePresented = false
            }
            commandPaletteSession = nil
            return
        }

        isQuickSearchVisible = false
        quickSearchText = ""
        let previewCommands = CommandPalettePreviewCommandBridge.shared.commands(for: previewHostWindowID)
        let context = makeCommandPaletteContext(
            previewDetach: previewCommands.detach,
            previewBrowse: previewCommands.browse
        )
        commandPaletteSession = CommandPaletteSession(context: context)
        withAnimation(.easeOut(duration: 0.15)) {
            isCommandPalettePresented = true
        }
    }

    private func makeCommandPaletteContext(
        previewDetach: PreviewDetachCommands?,
        previewBrowse: PreviewBrowseCommands?
    ) -> CommandPaletteContext {
        CommandPaletteContext(
            currentPath: path,
            selectedItems: selectedItems,
            deletableSelectedItems: deletableSelectedItems,
            layout: layout,
            toolbarEnvironment: toolbarEnvironment,
            fileHandlers: fileCommandHandlers,
            fileActions: fileContextActions,
            blankMenuActions: blankMenuActions,
            previewDetach: previewDetach,
            previewBrowse: previewBrowse,
            tabBarState: explorerTabBarState,
            showHiddenFiles: showHiddenFiles,
            canNavigateBack: canNavigateBack,
            canNavigateForward: canNavigateForward,
            canNavigateUp: FileItem.canNavigateUp(from: path),
            focusSearch: { activeBarField = .search },
            focusFindInFolder: focusFindInFolder,
            navigateBack: navigateBack,
            navigateForward: navigateForward,
            navigateUp: navigateUp,
            presentConnectServer: { showConnectServerSheet = true },
            openSettings: { SettingsWindowPresenter.shared.show() },
            openHelp: { HelpWindowPresenter.shared.show() },
            customizeToolbar: {
                ToolbarCustomizationWindowController.present(
                    store: toolbarStore,
                    environment: toolbarEnvironment,
                    parentWindow: hostWindow
                )
            },
            toggleCommandPalette: toggleCommandPalette,
            importSnippets: {
                NotificationCenter.default.post(name: .snippetsImportRequested, object: nil)
            },
            exportSnippets: {
                NotificationCenter.default.post(name: .snippetsExportAllRequested, object: nil)
            },
            focusOutputCommand: {
                if !layout.isOutputPanelVisible {
                    layout.toggleOutputPanel()
                }
                if layout.isOutputPanelContentCollapsed {
                    layout.isOutputPanelContentCollapsed = false
                }
                NotificationCenter.default.post(name: .outputCommandFocusRequested, object: nil)
            }
        )
    }

    private func openNewExplorerWindow() {
        ExplorerWindowTabCenter.shared.openNewWindow(path: path, from: hostWindow)
    }

    /// odoc 壳可能早于 `application(open:)`；延后判决以免误收养破坏微信 Reveal。
    private func scheduleDeferredOrphanMainWindowDecision() {
        isDeferredOrphanDecision = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            self.finishDeferredOrphanMainWindowDecision()
        }
    }

    private func finishDeferredOrphanMainWindowDecision() {
        isDeferredOrphanDecision = false
        let center = ExplorerWindowTabCenter.shared

        // 外部 Reveal pending 仍在：优先交给 Reveal，勿收成用户「+」。
        if center.pendingNewTabIsExternalReveal == true,
           let pending = center.peekPendingNewTabNavigation() {
            ExternalOpenDiagnostic.logRaw(
                "deferred orphan → apply reveal pending path=\(pending.path)"
            )
            applyPendingExternalNavigationForNewTab(pending)
            attachDeferredOrphanHostWindowIfNeeded()
            return
        }

        // 抑制期内且仍像 odoc 竞态（有外部世代 / 无用户 + pending）：关壳。
        // Reveal 已结束后的抑制倒计时不挡用户「+」（否则 folder 标签上加号永久失败）。
        let revealRace = center.isExternalOpenSuppressionActive
            && center.pendingNewTabIsExternalReveal != false
            && (center.isProgrammaticTabGenerationActive || center.pendingNewTabIsExternalReveal == true)
        if revealRace || center.shouldRejectOrphanAdoptAfterRecentReveal {
            ExternalOpenDiagnostic.logRaw(
                revealRace
                    ? "deferred orphan → reject (external reveal race)"
                    : "deferred orphan → reject (recent reveal merge)"
            )
            if let window = hostWindow {
                center.closeSurplusWindow(window, reason: "deferred-odoc-reject")
            } else {
                closeWhenHostWindowAppears = true
            }
            return
        }

        // 用户「+」已写入 pending：本窗消费它。
        if center.pendingNewTabIsExternalReveal == false,
           let pending = center.peekPendingNewTabNavigation() {
            ExternalOpenDiagnostic.logRaw(
                "deferred orphan → apply + pending path=\(pending.path)"
            )
            applyPendingExternalNavigationForNewTab(pending)
            attachDeferredOrphanHostWindowIfNeeded()
            return
        }

        if let adopted = center.beginAdoptingOrphanMainWindowAsNewTab() {
            ExternalOpenDiagnostic.logRaw(
                "deferred orphan → adopt-system-plus path=\(adopted.path)"
            )
            applyPendingExternalNavigationForNewTab(adopted)
            attachDeferredOrphanHostWindowIfNeeded()
            return
        }

        ExternalOpenDiagnostic.logRaw("deferred orphan → reject (no adopt)")
        if let window = hostWindow {
            center.closeSurplusWindow(window, reason: "deferred-orphan-reject")
        } else {
            closeWhenHostWindowAppears = true
        }
    }

    private func attachDeferredOrphanHostWindowIfNeeded() {
        guard let window = hostWindow else { return }
        window.alphaValue = 1
        guard ExplorerWindowTabCenter.shared.attemptTabMerge(for: window) else { return }
        ExplorerWindowTabCenter.shared.configureExplorerWindow(window)
        if let navigation = ExplorerWindowTabCenter.shared.consumeInitialNavigationForNewTab(in: window) {
            applyPendingExternalNavigationForNewTab(navigation)
        }
        ExplorerWindowTabCenter.shared.registerWindow(window, path: path, sceneKind: windowSceneKind)
        externalFolderOpenCenter.markSessionEstablished()
        syncExplorerTabBarState()
        if window.isKeyWindow {
            scheduleClaimSharedDirectorySessionIfNeeded()
        }
    }

    private func openNewExplorerTab() {
        // 超大目录复制快照会卡住主线程；宁可回退到异步枚举。
        let snapshot = items.count <= 8_000 ? items : nil
        ExplorerWindowTabCenter.shared.openNewTab(
            path: path,
            itemsSnapshot: snapshot,
            from: hostWindow
        )
    }

    private func showAllExplorerTabs() {
        ExplorerWindowTabCenter.shared.showAllTabs(in: hostWindow)
    }

    private func toggleExplorerTabBar() {
        ExplorerWindowTabCenter.shared.toggleTabBar(in: hostWindow)
        syncExplorerTabBarState()
    }

    private func syncExplorerTabBarState() {
        let newState = ExplorerWindowTabCenter.tabBarState(for: hostWindow)
        if explorerTabBarState != newState {
            explorerTabBarState = newState
        }
    }

    private func togglePreviewPanel() {
        let visible = !layout.showPreview
        let applied = layout.setPreviewVisible(visible, hasSelection: hasRealSelection)
        if !applied && visible {
            showTransientNotice(L10n.Settings.General.rightPanelAutoHiddenNotice)
        }
    }

    /// auto 模式首次因选中弹出右栏时：先占位宽度，让列表选中高亮先上屏，再挂预览/片段/Git。
    private func scheduleDeferredRightPanelRevealIfNeeded() {
        let visible = layout.isRightPanelEffectivelyVisible(hasSelection: hasRealSelection)
        let newlyVisible = visible && !lastRightPanelEffectivelyVisible
        lastRightPanelEffectivelyVisible = visible
        guard newlyVisible, !deferHeavyRightPanels else {
            if !visible {
                deferRightPanelForSelectionReveal = false
            }
            return
        }
        deferRightPanelForSelectionReveal = true
        DispatchQueue.main.async {
            guard layout.isRightPanelEffectivelyVisible(hasSelection: hasRealSelection) else {
                deferRightPanelForSelectionReveal = false
                return
            }
            deferRightPanelForSelectionReveal = false
        }
    }

    private func toggleSnippetsPanel() {
        let visible = !layout.showSnippets
        let applied = layout.setSnippetsVisible(visible, hasSelection: hasRealSelection)
        if !applied && visible {
            showTransientNotice(L10n.Settings.General.rightPanelAutoHiddenNotice)
        }
    }

    private var toolbarEnvironment: ExplorerToolbarEnvironment {
        ExplorerToolbarEnvironment(
            layout: layout,
            showHiddenFiles: showHiddenFiles,
            sortOrder: sortOrder,
            autoCalculateDirectorySizes: autoCalculateDirectorySizes,
            useIconPreview: useIconPreview,
            hoverPreviewEnabled: hoverPreviewEnabled,
            fileListViewMode: fileListViewMode,
            selectedItems: selectedItems,
            deletableSelectedItems: deletableSelectedItems,
            leftPanelMode: leftPanelMode,
            isCustomizing: toolbarStore.isCustomizing,
            tabBarState: explorerTabBarState,
            isOperationRecording: operationRecorder.isRecording,
            toggleLeftPanelVisibility: toggleLeftPanelVisibility,
            openNewWindow: openNewExplorerWindow,
            openNewTab: openNewExplorerTab,
            showAllTabs: showAllExplorerTabs,
            toggleTabBar: toggleExplorerTabBar,
            createNewFolder: createNewFolder,
            createNewFile: createNewFile,
            deleteSelectedItems: deleteSelectedItems,
            toggleHiddenFiles: {
                showHiddenFiles.toggle()
                loadItems()
            },
            setSortOrder: { sortOrder = $0 },
            toggleAutoCalculateDirectorySizes: { autoCalculateDirectorySizes.toggle() },
            toggleUseIconPreview: { useIconPreview.toggle() },
            toggleHoverPreview: { hoverPreviewEnabled.toggle() },
            performOpenApp: performToolbarOpenApp,
            editOpenApp: editToolbarOpenApp,
            performOpenShortcut: performToolbarOpenShortcut,
            toggleOperationRecording: toggleOperationRecording,
            toggleDualPane: toggleDualPane
        )
    }

    private func toggleOperationRecording() {
        if operationRecorder.isRecording {
            stopOperationRecordingAndReview()
        } else {
            operationRecorder.start(cwd: path)
            OperationRecordingHub.register(operationRecorder)
        }
    }

    private func stopOperationRecordingAndReview() {
        let cwd = operationRecorder.recordingStartCWD ?? path
        let steps = operationRecorder.stop()
        presentOperationRecordingReview(steps: steps, recordingCWD: cwd)
    }

    private func discardOperationRecording() {
        operationRecorder.discard()
        showTransientNotice(L10n.OperationRecording.discarded)
    }

    private func presentOperationRecordingReview(
        steps: [RecordedOperationStep],
        recordingCWD: String
    ) {
        guard !steps.isEmpty else {
            showTransientNotice(L10n.OperationRecording.noSteps)
            return
        }
        operationRecordingReview = OperationRecordingReviewContext(
            steps: steps,
            recordingCWD: recordingCWD,
            recordedAt: Date(),
            isInTrash: TrashLoader.isTrashPath(recordingCWD)
        )
    }

    private func editToolbarOpenApp(_ action: CustomOpenAppAction) {
        ToolbarOpenAppEditorWindowController.present(
            store: toolbarStore,
            parentWindow: hostWindow,
            editingAction: action
        )
    }

    private func performToolbarOpenApp(_ action: CustomOpenAppAction) {
        let context = ToolbarActionContext(
            cwd: path,
            selectedItems: selectedItems
        )
        do {
            try OpenAppExecutor.run(action, context: context)
        } catch ToolbarActionError.applicationMissing(let name) {
            OpenAppExecutor.presentApplicationMissingAlert(name: name)
        } catch {
            return
        }
    }

    private func performToolbarOpenShortcut(_ action: CustomOpenShortcutAction) {
        do {
            try OpenShortcutExecutor.run(action, navigate: { path = $0 })
        } catch ToolbarActionError.shortcutMissing(let name) {
            OpenShortcutExecutor.presentMissingAlert(name: name) {
                toolbarStore.deleteCustomOpenShortcut(id: action.id)
            }
        } catch {
            return
        }
    }

    @ViewBuilder
    private func explorerRightPanelColumn(
        maxPreviewWidth: CGFloat,
        selection: Binding<Set<FileItem.ID>>,
        hasSelection: Bool
    ) -> some View {
        HorizontalResizeDivider(
            trailingWidth: $livePreviewPanelWidth,
            minTrailingWidth: minPreviewPanelWidth,
            maxTrailingWidth: maxPreviewWidth,
            onDragEnded: {
                layout.previewPanelWidth = Double(livePreviewPanelWidth)
            }
        )
        .horizontalResizeDividerChrome()

        RightPanelStackView(
            layout: layout,
            gitStatusStore: gitStatusStore,
            hostWindowID: previewHostWindowID,
            selection: selection,
            items: activeBrowseItems,
            hasSelection: hasSelection,
            cwd: activeBrowsePath,
            sortOrder: sortOrder,
            showHiddenFiles: showHiddenFiles,
            autoCalculateDirectorySizes: shouldAutoCalculateDirectorySizes(for: activeBrowsePath),
            directoryMetadataOverlay: directoryMetadataOverlay,
            panelWidth: livePreviewPanelWidth,
            onNavigate: { navigateToDirectory($0) },
            onOpenItem: { openItemInActivePane($0) },
            onOpenTerminalAtPath: { TerminalHelper.open(at: $0) },
            onRevealGitPath: revealGitPathInFileList
        )
        .frame(width: livePreviewPanelWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }
    
    private var explorerFileListSection: some View {
        // 闭包读写 store：点选不重建 FileListView / makeListRows。
        let isNetworkVolume = DirectorySizeVolumeFilter.isNetworkVolume(path: path)
        return FileListView(
            items: filteredItems,
            selectionGet: { sessionStore.selection },
            selectionSet: { sessionStore.commitSelection($0) },
            showPreview: $layout.showPreview,
            searchText: searchText,
            isContentSearchActive: isContentSearchActive,
            quickSearchText: $quickSearchText,
            isQuickSearchVisible: $isQuickSearchVisible,
            isFileListRenaming: $isFileListRenaming,
            focusToken: fileListFocusToken,
            currentDirectoryPath: path,
            canNavigateToParent: FileItem.canNavigateUp(from: path),
            showHiddenFiles: showHiddenFiles,
            directoryMetadataOverlay: directoryMetadataOverlay,
            viewMode: fileListViewMode,
            thumbnailCellSize: thumbnailCellSize,
            useIconPreview: useIconPreview && !isNetworkVolume,
            preferWorkspaceIconsInThumbnail: isNetworkVolume,
            isLoading: isLoading,
            hoverPreviewEnabled: hoverPreviewEnabled,
            // 悬停与右栏协调：用 layout 开关近似，避免 body 读 selection。
            rightPanelPreviewVisible: layout.showPreview,
            rightPanelPreviewURL: nil,
            onThumbnailCellSizeChange: { layout.thumbnailCellSizeValue = $0 },
            onItemOpen: { item, openInDetachedPreview in
                openItem(item, openInDetachedPreview: openInDetachedPreview)
            },
            onBlankDoubleClick: handleBlankDoubleClick,
            onItemsChanged: handleFileListItemsChanged,
            onScheduleVisibleDirectorySizes: scheduleVisibleDirectorySizes,
            onScheduleVisibleDirectoryItemCounts: scheduleVisibleDirectoryItemCounts,
            contextActions: fileContextActions,
            blankMenuActions: blankMenuActions,
            canNavigateBack: canNavigateBack,
            onNavigateBack: navigateBack,
            onNavigateToDirectory: navigateToDirectory
        )
        .focusedValue(\.fileCommandHandlers, fileCommandHandlers)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
    
    private func clampPreviewWidth(_ width: CGFloat, maxWidth: CGFloat) -> CGFloat {
        min(max(width, minPreviewPanelWidth), max(maxWidth, minPreviewPanelWidth))
    }
    
    private func loadItems(
        invalidatingPaths: [String] = [],
        clearingSelection: Bool = true,
        showsLoadingIndicator: Bool = true,
        preservesMetadataSession: Bool = false
    ) {
        listingLoadTask?.cancel()
        listingLoadTask = nil
        loadGeneration += 1
        let currentGeneration = loadGeneration
        let currentPath = path
        let shouldPreserveSelection = !items.isEmpty
        let preservedSelection = shouldPreserveSelection ? selection : []
        let shouldShowHiddenFiles = showHiddenFiles
        let listingOptions = DirectoryListingOptions.forPath(currentPath)
        let isNetworkListing = listingOptions.lightweightMetadata
        let shouldOwnSharedDirectorySession = ownsSharedDirectorySession

        // 保留旧列表直至新结果就绪，避免大目录切换时空白闪烁。
        // 换目录等场景清空选中以防误操作旧项；key 窗对账重载则保留，避免预览被拆掉。
        if showsLoadingIndicator || items.isEmpty {
            isLoading = true
        }
        if clearingSelection {
            selection = []
        }
        // 标签静默对账：保留尺寸/计数 overlay，避免切回时徽标闪空。
        if shouldOwnSharedDirectorySession, !preservesMetadataSession {
            directoryMetadataOverlay.beginSession(generation: currentGeneration)
        }

        if isNetworkListing {
            NetworkVolumePrewarmer.touchPath(currentPath)
        }
        
        Task {
            var didApplyItems = false
            defer {
                Task { @MainActor in
                    guard currentGeneration == loadGeneration, !didApplyItems else { return }
                    isLoading = false
                }
            }

            if isNetworkListing, !TrashLoader.isTrashPath(currentPath) {
                var loadedItems: [FileItem] = []
                do {
                    loadedItems = try await loadDirectoryItems(
                        path: currentPath,
                        showHiddenFiles: shouldShowHiddenFiles,
                        options: listingOptions,
                        generation: currentGeneration
                    )
                } catch is CancellationError {
                    return
                } catch {
                    print("Error loading directory: \(error)")
                }

                guard !Task.isCancelled, currentGeneration == loadGeneration else { return }

                let applyResult = await MainActor.run { () -> Bool? in
                    guard currentGeneration == loadGeneration else { return nil }
                    return applyLoadedListing(
                        loadedItems,
                        currentPath: currentPath,
                        currentGeneration: currentGeneration,
                        preservedSelection: preservedSelection,
                        shouldPreserveSelection: shouldPreserveSelection
                    )
                }
                guard let listingUnchanged = applyResult else { return }
                didApplyItems = true

                if shouldOwnSharedDirectorySession {
                    if !preservesMetadataSession || !listingUnchanged {
                        await MainActor.run {
                            DirectoryFSEventsMonitor.shared.stop()
                        }
                        if !invalidatingPaths.isEmpty {
                            await DirectoryMetadataScheduler.invalidate(paths: invalidatingPaths)
                        }
                        if !preservesMetadataSession {
                            await DirectoryMetadataScheduler.resetSession(generation: currentGeneration)
                        }

                        let folderPaths = loadedItems
                            .filter(\.isDirectory)
                            .map(\.id)
                        await DirectoryMetadataScheduler.scheduleAfterListingLoad(
                            folderPaths: folderPaths,
                            showHiddenFiles: shouldShowHiddenFiles,
                            includeSizes: false
                        )
                        await MainActor.run {
                            guard currentGeneration == loadGeneration else { return }
                            updateDirectoryFSEventsMonitoring(
                                directoryPath: currentPath,
                                folderPaths: folderPaths,
                                showHiddenFiles: shouldShowHiddenFiles
                            )
                            updateGitWorkspaceFSEventsMonitoring(for: currentPath)
                        }
                    }
                }
                return
            }
            
            if shouldOwnSharedDirectorySession, !preservesMetadataSession {
                await MainActor.run {
                    DirectoryFSEventsMonitor.shared.stop()
                }
                
                if !invalidatingPaths.isEmpty {
                    await DirectoryMetadataScheduler.invalidate(paths: invalidatingPaths)
                }
                await DirectoryMetadataScheduler.resetSession(generation: currentGeneration)
            }
            
            var loadedItems: [FileItem] = []
            
            if TrashLoader.isTrashPath(currentPath) {
                loadedItems = await TrashLoader.loadItems(showHiddenFiles: shouldShowHiddenFiles)
            } else {
                do {
                    loadedItems = try await loadDirectoryItems(
                        path: currentPath,
                        showHiddenFiles: shouldShowHiddenFiles,
                        options: listingOptions,
                        generation: currentGeneration
                    )
                } catch is CancellationError {
                    return
                } catch {
                    print("Error loading directory: \(error)")
                }
            }
            
            guard !Task.isCancelled, currentGeneration == loadGeneration else { return }
            
            let applyResult = await MainActor.run { () -> Bool? in
                guard currentGeneration == loadGeneration else { return nil }
                return applyLoadedListing(
                    loadedItems,
                    currentPath: currentPath,
                    currentGeneration: currentGeneration,
                    preservedSelection: preservedSelection,
                    shouldPreserveSelection: shouldPreserveSelection
                )
            }
            guard let listingUnchanged = applyResult else { return }
            didApplyItems = true
            
            guard !Task.isCancelled, currentGeneration == loadGeneration else { return }
            guard shouldOwnSharedDirectorySession else { return }

            if preservesMetadataSession, listingUnchanged {
                return
            }
            
            let folderPaths = loadedItems
                .filter(\.isDirectory)
                .map(\.id)
            if preservesMetadataSession {
                // 对账改了列表：仅刷新监视与调度，不 reset 已有元数据会话。
                if !invalidatingPaths.isEmpty {
                    await DirectoryMetadataScheduler.invalidate(paths: invalidatingPaths)
                }
            }
            await DirectoryMetadataScheduler.scheduleAfterListingLoad(
                folderPaths: folderPaths,
                showHiddenFiles: shouldShowHiddenFiles,
                includeSizes: shouldAutoCalculateDirectorySizes(for: currentPath)
            )
            
            await MainActor.run {
                guard currentGeneration == loadGeneration else { return }
                updateDirectoryFSEventsMonitoring(
                    directoryPath: currentPath,
                    folderPaths: folderPaths,
                    showHiddenFiles: shouldShowHiddenFiles
                )
                updateGitWorkspaceFSEventsMonitoring(for: currentPath)
            }
        }
    }

    @MainActor
    private func loadDirectoryItems(
        path: String,
        showHiddenFiles: Bool,
        options: DirectoryListingOptions,
        generation: UInt
    ) async throws -> [FileItem] {
        guard generation == loadGeneration else { throw CancellationError() }
        let task = Task.detached(priority: .userInitiated) {
            try DirectoryListingLoader.loadFileItems(
                at: path,
                showHiddenFiles: showHiddenFiles,
                options: options,
                onEachURL: { _ in try Task.checkCancellation() }
            )
        }
        listingLoadTask = task
        defer {
            if generation == loadGeneration {
                listingLoadTask = nil
            }
        }
        return try await task.value
    }

    /// - Returns: `true` 当列表签名未变（未写 items / 未 bump focusToken）。
    @MainActor
    @discardableResult
    private func applyLoadedListing(
        _ loadedItems: [FileItem],
        currentPath: String,
        currentGeneration: UInt,
        preservedSelection: Set<FileItem.ID>,
        shouldPreserveSelection: Bool
    ) -> Bool {
        let listingUnchanged = !items.isEmpty
            && TabListingReconcilePolicy.fileItemListingHash(for: items)
            == TabListingReconcilePolicy.fileItemListingHash(for: loadedItems)

        isLoading = false
        if listingUnchanged {
            applyPendingExternalSelectionIfNeeded(
                loadedItems: items,
                for: currentPath
            )
            applyPendingInlineRenameIfNeeded(
                loadedItems: items,
                for: currentPath
            )
            if pendingListingReloadAfterLoad {
                pendingListingReloadAfterLoad = false
                DispatchQueue.main.async {
                    loadItems()
                }
            }
            return true
        }

        items = loadedItems
        // 须在 apply 清空 pending 之前采样：成功选中后 pending 变 nil，若再按「nil 则 restore」
        // 会把刚设好的外部/升目录选中覆盖成空（preserved 来自旧目录）。
        let hadPendingExternalSelection = pendingExternalSelectionPath != nil
        let hadPendingInlineRename = pendingInlineRenamePath != nil
        applyPendingExternalSelectionIfNeeded(
            loadedItems: loadedItems,
            for: currentPath
        )
        applyPendingInlineRenameIfNeeded(
            loadedItems: loadedItems,
            for: currentPath
        )
        if !hadPendingExternalSelection, !hadPendingInlineRename {
            restoreSelectionAfterListingLoad(
                preservedSelection,
                loadedItems: loadedItems,
                shouldPreserve: shouldPreserveSelection
            )
        }
        // 选中落定后再 bump，确保 TableHost 同帧拿到 selection 并滚入可视区。
        fileListFocusToken &+= 1
        scheduleFinderCommentEnrichment(for: loadedItems, generation: currentGeneration)
        refreshSecondaryPaneIfSamePath(as: currentPath)
        if pendingListingReloadAfterLoad {
            pendingListingReloadAfterLoad = false
            // 延后一拍，避免与当前 apply 重入；补上 loading 窗口内被丢弃的 FSEvents。
            DispatchQueue.main.async {
                loadItems()
            }
        }
        return false
    }

    private func refreshSecondaryPaneIfSamePath(as primaryPath: String) {
        guard layout.isDualPaneEnabled else { return }
        let primary = ExternalSelectionPathMatcher.standardizedPath(primaryPath)
        let secondary = ExternalSelectionPathMatcher.standardizedPath(secondaryPane.path)
        guard primary == secondary else { return }
        secondaryPane.loadItems(
            showHiddenFiles: showHiddenFiles,
            clearingSelection: false,
            showsLoadingIndicator: false
        )
    }

    @MainActor
    private func scheduleFinderCommentEnrichment(for loadedItems: [FileItem], generation: UInt) {
        guard fileListPreferences.configuration.visible.contains(.comment) else { return }
        guard !loadedItems.isEmpty else { return }
        let urls = loadedItems.map(\.url)
        Task {
            let comments = await FinderCommentEnricher.loadComments(for: urls)
            await MainActor.run {
                guard generation == loadGeneration else { return }
                guard fileListPreferences.configuration.visible.contains(.comment) else { return }
                items = FinderCommentEnricher.enrich(items, with: comments)
            }
        }
    }
    
    private func shouldAutoCalculateDirectorySizes(for directoryPath: String) -> Bool {
        autoCalculateDirectorySizes
            && !TrashLoader.isTrashPath(directoryPath)
            && DirectorySizeVolumeFilter.shouldAutoCalculate(path: directoryPath)
    }

    private func handleVolumeUnmount(volumePath: String) {
        guard let fallbackPath = RemoteVolumeUnmountHandler.resolveFallbackPath(
            from: path,
            unmountedVolumePath: volumePath
        ) else { return }
        showTransientNotice(L10n.RemoteServer.disconnectedFromServer)
        path = fallbackPath
    }

    private func showTransientNotice(_ message: String) {
        transientNoticeMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await MainActor.run {
                if transientNoticeMessage == message {
                    transientNoticeMessage = nil
                }
            }
        }
    }

    private func updateDirectoryFSEventsMonitoring(
        directoryPath: String,
        folderPaths: [String],
        showHiddenFiles: Bool
    ) {
        guard ownsSharedDirectorySession else { return }
        guard !TrashLoader.isTrashPath(directoryPath) else {
            DirectoryFSEventsMonitor.shared.stop()
            return
        }
        DirectoryFSEventsMonitor.shared.updateSession(
            directoryPath: directoryPath,
            folderPaths: folderPaths,
            showHiddenFiles: showHiddenFiles,
            autoCalculateDirectorySizes: shouldAutoCalculateDirectorySizes(for: directoryPath),
            onListingPatch: { patch in
                applyIncrementalListingPatch(patch)
            },
            onListingRefresh: {
                if isLoading {
                    pendingListingReloadAfterLoad = true
                } else {
                    loadItems()
                }
            }
        )
    }

    private func applyIncrementalListingPatch(_ patch: DirectoryListingIncrementalPatcher.Patch) {
        // 全量 loadItems 进行中：记标记，结束后再对账；删除仍可对当前 items 乐观剔除（绝对路径唯一）。
        if isLoading {
            pendingListingReloadAfterLoad = true
            if !patch.removedPaths.isEmpty {
                let removed = Set(patch.removedPaths)
                let removedKeys = Set(removed.map(DirectoryListingPathNormalization.canonicalPath))
                items = DirectoryListingIncrementalUpdate.merge(
                    adding: [],
                    removing: removed,
                    into: items,
                    sort: FileListPreferencesStore.shared.sort
                )
                selection = Set(selection.filter {
                    !removedKeys.contains(DirectoryListingPathNormalization.canonicalPath($0))
                })
            }
            return
        }

        let removed = Set(patch.removedPaths)
        if !removed.isEmpty {
            items = DirectoryListingIncrementalUpdate.merge(
                adding: [],
                removing: removed,
                into: items,
                sort: FileListPreferencesStore.shared.sort
            )
            let removedKeys = Set(removed.map(DirectoryListingPathNormalization.canonicalPath))
            selection = Set(selection.filter {
                !removedKeys.contains(DirectoryListingPathNormalization.canonicalPath($0))
            })
        }

        guard !patch.addedPaths.isEmpty else { return }

        let urls = patch.addedPaths.map { URL(fileURLWithPath: $0) }
        let currentPath = path
        let listingGeneration = loadGeneration
        let shouldShowHiddenFiles = showHiddenFiles
        let listingOptions = DirectoryListingOptions.forPath(currentPath)
        let sort = FileListPreferencesStore.shared.sort

        Task {
            let addedItems = await Task.detached(priority: .userInitiated) {
                (try? DirectoryListingIncrementalUpdate.loadFileItems(
                    at: urls,
                    showHiddenFiles: shouldShowHiddenFiles,
                    options: listingOptions
                )) ?? []
            }.value

            await MainActor.run {
                guard !addedItems.isEmpty else { return }
                guard listingGeneration == loadGeneration,
                      pathsReferToSameDirectory(currentPath, path),
                      !isLoading else { return }
                items = DirectoryListingIncrementalUpdate.merge(
                    adding: addedItems,
                    removing: [],
                    into: items,
                    sort: sort
                )
                scheduleMetadataForInsertedFolders(addedItems, in: currentPath)
            }
        }
    }

    private func scheduleMetadataForInsertedFolders(_ addedItems: [FileItem], in directoryPath: String) {
        let newFolders = addedItems.filter(\.isDirectory).map(\.id)
        guard !newFolders.isEmpty else { return }
        Task {
            await DirectoryMetadataScheduler.scheduleAfterListingLoad(
                folderPaths: newFolders,
                showHiddenFiles: showHiddenFiles,
                includeSizes: shouldAutoCalculateDirectorySizes(for: directoryPath)
            )
        }
        updateDirectoryFSEventsMonitoring(
            directoryPath: directoryPath,
            folderPaths: items.filter(\.isDirectory).map(\.id),
            showHiddenFiles: showHiddenFiles
        )
    }
    
    private func scheduleVisibleDirectorySizes(_ visiblePaths: [String]) {
        guard isActiveExplorerTab else { return }
        guard shouldAutoCalculateDirectorySizes(for: path) else { return }
        Task {
            await DirectoryMetadataScheduler.scheduleVisibleMetadata(
                visiblePaths: visiblePaths,
                showHiddenFiles: showHiddenFiles,
                includeSizes: true,
                includeItemCounts: false
            )
        }
    }

    private func scheduleVisibleDirectoryItemCounts(_ visiblePaths: [String]) {
        guard isActiveExplorerTab else { return }
        guard fileListViewMode == .thumbnail,
              !TrashLoader.isTrashPath(path) else { return }
        Task {
            await DirectoryMetadataScheduler.scheduleVisibleMetadata(
                visiblePaths: visiblePaths,
                showHiddenFiles: showHiddenFiles,
                includeSizes: false,
                includeItemCounts: true
            )
        }
    }
    
    private func handleFileListItemsChanged(_ invalidatedPaths: [String]) {
        selection = []
        loadItems(invalidatingPaths: invalidatedPaths)
    }

    private func handleDirectoryItemsInvalidatedFromDetachedPreview(_ event: DirectoryItemsInvalidatedEvent) {
        guard pathsReferToSameDirectory(event.directoryPath, path) else { return }

        let isHostWindow = event.hostWindowID == previewHostWindowID
        let pathsVisibleInList = event.invalidatedPaths.filter { invalidatedPath in
            items.contains { $0.id == invalidatedPath }
        }
        guard isHostWindow || !pathsVisibleInList.isEmpty else { return }

        let pathsToRefresh = isHostWindow ? event.invalidatedPaths : pathsVisibleInList
        sessionStore.subtractFromSelection(Set(pathsToRefresh))
        items.removeAll { pathsToRefresh.contains($0.id) }
        loadItems(invalidatingPaths: pathsToRefresh)
    }

    private func handleRevealInHostFromDetachedPreview(_ event: PreviewRevealInHostEvent) {
        guard event.hostWindowID == previewHostWindowID else { return }
        applyExternalNavigationTarget(
            ExternalNavigationTarget(
                directoryPath: event.directoryPath,
                selectionPath: event.selectionPath
            )
        )
    }

    private func pathsReferToSameDirectory(_ lhs: String, _ rhs: String) -> Bool {
        let left = URL(fileURLWithPath: lhs).resolvingSymlinksInPath().standardizedFileURL.path
        let right = URL(fileURLWithPath: rhs).resolvingSymlinksInPath().standardizedFileURL.path
        return left == right
    }
    
    private func handleAutoCalculateDirectorySizesChanged(_ enabled: Bool) {
        let folderPaths = items.filter(\.isDirectory).map(\.id)
        if enabled {
            rescheduleDirectorySizesIfNeeded()
        } else {
            loadGeneration += 1
            directoryMetadataOverlay.beginSizeSession(generation: loadGeneration)
            Task {
                await DirectorySizeService.shared.resetSession(generation: loadGeneration)
            }
        }
        updateDirectoryFSEventsMonitoring(
            directoryPath: path,
            folderPaths: folderPaths,
            showHiddenFiles: showHiddenFiles
        )
        updateGitWorkspaceFSEventsMonitoring()
    }
    
    private func scheduleGitRefreshIfPanelVisible(cwd: String) {
        guard layout.effectiveRightPanelVisibility(hasSelection: hasRealSelection).showGit else { return }
        gitStatusStore.scheduleRefresh(cwd: cwd)
    }

    private func updateGitWorkspaceFSEventsMonitoring(for directoryPath: String? = nil) {
        guard ownsSharedDirectorySession else { return }
        guard layout.effectiveRightPanelVisibility(hasSelection: hasRealSelection).showGit else {
            GitWorkspaceFSEventsMonitor.shared.stop()
            return
        }
        let directoryPath = directoryPath ?? path
        guard !TrashLoader.isTrashPath(directoryPath) else {
            GitWorkspaceFSEventsMonitor.shared.stop()
            return
        }
        guard let repoRoot = GitRepositoryDetector.findRepoRoot(from: directoryPath) else {
            GitWorkspaceFSEventsMonitor.shared.stop()
            return
        }
        GitWorkspaceFSEventsMonitor.shared.updateSession(repoRoot: repoRoot)
    }
    
    private func rescheduleDirectorySizesIfNeeded() {
        guard shouldAutoCalculateDirectorySizes(for: path) else { return }
        let folderPaths = items.filter(\.isDirectory).map(\.id)
        let shouldShowHiddenFiles = showHiddenFiles
        Task {
            await DirectoryMetadataScheduler.scheduleDirectorySizes(
                paths: folderPaths,
                showHiddenFiles: shouldShowHiddenFiles,
                priority: .normal
            )
        }
    }
    
    private var blankDoubleClickAction: BlankDoubleClickAction {
        BlankDoubleClickAction(rawValue: blankDoubleClickActionRaw) ?? .navigateToParent
    }
    
    private func handleBlankDoubleClick() {
        switch blankDoubleClickAction {
        case .navigateToParent:
            navigateUp()
        case .openTerminal:
            TerminalHelper.open(at: path)
        }
    }
    
    private var canNavigateBack: Bool {
        pathNavigation.canGoBack
    }

    private var canNavigateForward: Bool {
        pathNavigation.canGoForward
    }

    private func navigateBack() {
        var history = pathNavigation
        guard let previous = history.goBack(from: path) else { return }
        pathNavigation = history
        isApplyingHistoryNavigation = true
        path = previous
    }

    private func navigateForward() {
        var history = pathNavigation
        guard let next = history.goForward(from: path) else { return }
        pathNavigation = history
        isApplyingHistoryNavigation = true
        path = next
    }

    private func navigateToHistoryPath(_ targetPath: String) {
        let standardizedTarget = (targetPath as NSString).standardizingPath
        let standardizedCurrent = (path as NSString).standardizingPath
        guard standardizedTarget != standardizedCurrent else { return }

        let trail = pathNavigation.trail(currentPath: path)
        if trail.contains(where: { ($0 as NSString).standardizingPath == standardizedTarget }) {
            var history = pathNavigation
            history.jump(to: targetPath, from: path)
            pathNavigation = history
            isApplyingHistoryNavigation = true
            path = targetPath
        } else {
            path = targetPath
        }
    }
    
    private func navigateUp() {
        if TrashLoader.isTrashPath(path) {
            path = FileManager.default.homeDirectoryForCurrentUser.path
            return
        }
        
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent().path
        if parent != path {
            path = parent
        }
    }
    
    private func openItem(_ item: FileItem, openInDetachedPreview: Bool = false) {
        if openInDetachedPreview {
            openItemInDetachedPreview(item)
            return
        }
        if item.isParentDirectoryEntry {
            navigateUp()
            return
        }
        // 加载中仍展示旧列表时，忽略不属于当前目录的点击。
        if isLoading, !item.isParentDirectoryEntry {
            let parent = ExternalSelectionPathMatcher.standardizedPath(
                item.url.deletingLastPathComponent().path
            )
            let current = ExternalSelectionPathMatcher.standardizedPath(path)
            if parent != current { return }
        }

        let doubleClickAction = PreviewDoubleClickAction(rawValue: previewDoubleClickActionRaw)
            ?? .defaultValue

        switch doubleClickAction {
        case .standalonePreview:
            openItemInDetachedPreview(item)
        case .sidebarPreview:
            openItemInSidebarPreview(item)
        case .defaultApp:
            openItemWithDefaultApp(item)
        }
    }

    private func openItemWithDefaultApp(_ item: FileItem) {
        if ArchiveOperations.isArchive(item), !TrashLoader.isTrashPath(path) {
            if PreviewOpenPreferences.archiveDoubleClickAction == .preview,
               PreviewCapability.canLoadPreview(for: item) {
                openItemInDetachedPreview(item)
                return
            }
            ArchiveOperations.extract(
                archives: [item],
                mode: .here,
                navigateIntoResult: true
            ) { _ in }
            return
        }
        FileOperations.open([item]) { path = $0 }
    }

    private func revealGitPathInFileList(_ targetPath: String) {
        let standardized = (targetPath as NSString).standardizingPath
        if let item = items.first(where: {
            ($0.url.path as NSString).standardizingPath == standardized
        }) {
            selection = [item.id]
            fileListFocusToken &+= 1
            return
        }

        let parent = (standardized as NSString).deletingLastPathComponent
        guard parent != (path as NSString).standardizingPath else { return }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return
        }
        pendingExternalSelectionPath = standardized
        path = parent
    }

    private func openItemInSidebarPreview(_ item: FileItem) {
        if item.isDirectory {
            path = item.url.path
            selection = []
            layout.showPreview = true
            return
        }
        if ArchiveOperations.isArchive(item),
           !TrashLoader.isTrashPath(path),
           !PreviewCapability.canLoadPreview(for: item) {
            ArchiveOperations.extract(
                archives: [item],
                mode: .here,
                navigateIntoResult: true
            ) { _ in }
            return
        }
        guard PreviewCapability.canLoadPreview(for: item) else {
            FileOperations.open([item]) { path = $0 }
            return
        }
        selection = [item.id]
        layout.showPreview = true
    }

    private func openItemInDetachedPreview(_ item: FileItem) {
        if item.isParentDirectoryEntry {
            navigateUp()
            return
        }
        if item.isDirectory {
            path = item.url.path
            return
        }
        if ArchiveOperations.isArchive(item),
           !TrashLoader.isTrashPath(path),
           !PreviewCapability.canLoadPreview(for: item) {
            ArchiveOperations.extract(
                archives: [item],
                mode: .here,
                navigateIntoResult: true
            ) { _ in }
            return
        }
        guard PreviewCapability.canLoadPreview(for: item) else {
            FileOperations.open([item]) { path = $0 }
            return
        }
        ExplorerStandalonePreviewOpener.open(
            file: item,
            context: ExplorerStandalonePreviewOpener.Context(
                hostWindowID: previewHostWindowID,
                directoryPath: path,
                directoryItems: items,
                sortOrder: sortOrder,
                showHiddenFiles: showHiddenFiles,
                showPreviewPanel: layout.showPreview,
                selectionContainsFile: { selection.contains($0) },
                openWindow: openWindow,
                detachCoordinator: detachCoordinator
            )
        )
    }
    
    private var selectedItems: [FileItem] {
        if isSecondaryPaneActive {
            return secondaryPane.selectedItems
        }
        return filteredItems.filter { selection.contains($0.id) }
    }

    private var deletableSelectedItems: [FileItem] {
        selectedItems.filter { !$0.isParentDirectoryEntry }
    }

    private func deleteSelectedItems() {
        let items = deletableSelectedItems
        guard !items.isEmpty else { return }
        if isSecondaryPaneActive {
            let paths = items.map(\.id)
            let removedKeys = Set(paths.map(DirectoryListingPathNormalization.canonicalPath))
            let applyOptimisticRemoval = {
                self.secondaryPane.items = DirectoryListingIncrementalUpdate.merge(
                    adding: [],
                    removing: Set(paths),
                    into: self.secondaryPane.items,
                    sort: FileListPreferencesStore.shared.sort
                )
                self.secondaryPane.selection = Set(self.secondaryPane.selection.filter {
                    !removedKeys.contains(DirectoryListingPathNormalization.canonicalPath($0))
                })
            }
            if TrashLoader.isTrashPath(secondaryPane.path) {
                FileOperations.deleteImmediately(items) {
                    applyOptimisticRemoval()
                    secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                }
            } else {
                FileOperations.delete(items) {
                    applyOptimisticRemoval()
                    secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                }
            }
            return
        }
        let paths = items.map(\.id)
        let removedKeys = Set(paths.map(DirectoryListingPathNormalization.canonicalPath))
        let applyOptimisticRemoval = {
            self.items = DirectoryListingIncrementalUpdate.merge(
                adding: [],
                removing: Set(paths),
                into: self.items,
                sort: FileListPreferencesStore.shared.sort
            )
            self.selection = Set(self.selection.filter {
                !removedKeys.contains(DirectoryListingPathNormalization.canonicalPath($0))
            })
        }
        if TrashLoader.isTrashPath(path) {
            FileOperations.deleteImmediately(items) {
                applyOptimisticRemoval()
                loadItems(invalidatingPaths: paths)
            }
        } else {
            FileOperations.delete(items) {
                applyOptimisticRemoval()
                loadItems(invalidatingPaths: paths)
            }
        }
    }
    
    private var fileCommandHandlers: FileCommandHandlers {
        let selected = selectedItems
        let destPath = FileOperations.pasteDestination(
            selectedItems: selected,
            currentDirectoryPath: activeBrowsePath
        )
        return FileCommandHandlers(
            copy: { FileOperations.copy(selected) },
            cut: { FileOperations.cut(selected) },
            paste: {
                FileOperations.paste(to: URL(fileURLWithPath: destPath), completion: finishPaste)
            },
            delete: deleteSelectedItems,
            canCopy: !selected.isEmpty,
            canCut: !selected.isEmpty,
            canPaste: pasteboardAvailability.canPaste(to: URL(fileURLWithPath: destPath)),
            canDelete: !deletableSelectedItems.isEmpty
        )
    }

    private var pathBarContextActions: PathBarContextActions {
        PathBarContextActions(
            copyPath: { segmentPath in
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(segmentPath, forType: .string)
            },
            copyDirectoryName: { segmentPath in
                let name: String
                if segmentPath == "/" {
                    name = "/"
                } else {
                    name = (segmentPath as NSString).lastPathComponent
                }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(name, forType: .string)
            },
            isFavorited: { FavoritesStore.shared.contains(path: $0) },
            addFavorite: { FavoritesStore.shared.addDirectory(at: $0) },
            removeFavorite: { FavoritesStore.shared.remove(path: $0) },
            openTerminal: { TerminalHelper.open(at: $0) },
            revealInFinder: { FinderHelper.reveal(at: $0) },
            openInNewWindow: { directoryPath in
                externalFolderOpenCenter.requestOpenInNewWindow(directoryPath: directoryPath)
            },
            openClipboardPath: { resolved in
                applyExternalNavigationTarget(
                    ExternalNavigationTarget(
                        directoryPath: resolved.directoryPath,
                        selectionPath: resolved.selectionPath
                    )
                )
            }
        )
    }
    
    private var blankMenuActions: FileListBlankMenuActions {
        let inTrash = TrashLoader.isTrashPath(path)
        let isNetworkVolume = DirectorySizeVolumeFilter.isNetworkVolume(path: path)
        let pasteDestination = URL(fileURLWithPath: path, isDirectory: true)
        let canPaste = !inTrash && pasteboardAvailability.canPaste(to: pasteDestination)
        let serviceFileURLs: () -> [URL] = {
            let selected = FileItem.resolveSelection(ids: selection, from: items)
                .filter { !$0.isParentDirectoryEntry }
            if !selected.isEmpty {
                return selected.map(\.url)
            }
            return [URL(fileURLWithPath: path, isDirectory: true)]
        }
        
        return FileListBlankMenuActions(
            isEnabled: searchText.isEmpty,
            canGoBack: canNavigateBack,
            goBack: navigateBack,
            canGoUp: FileItem.canNavigateUp(from: path),
            goUp: navigateUp,
            canPaste: canPaste,
            paste: {
                FileOperations.paste(to: pasteDestination, completion: finishPaste)
            },
            newFolder: createNewFolder,
            newFile: createNewFile,
            openTerminal: { TerminalHelper.open(at: path) },
            isInTrash: inTrash,
            canEmptyTrash: inTrash && items.contains { !$0.isParentDirectoryEntry },
            showRefresh: isNetworkVolume,
            refresh: { loadItems() },
            emptyTrash: {
                FileOperations.emptyTrash {
                    selection = []
                    loadItems()
                }
            },
            appendToMenu: { menu in
                let selectedItems = FileItem.resolveSelection(ids: selection, from: items)
                SnippetsContextMenuBuilder.appendSnippetsMenu(
                    to: menu,
                    cwd: path,
                    selectedItems: selectedItems,
                    showHiddenFiles: showHiddenFiles
                )
                FileServicesMenuSupport.appendToMenu(menu, fileURLs: serviceFileURLs())
            },
            serviceFileURLs: serviceFileURLs,
            popUpContextMenu: { menu, event, view, fileURLs in
                FileServicesMenuSupport.popUpContextMenu(menu, with: event, for: view, fileURLs: fileURLs)
            }
        )
    }
    
    private var fileContextActions: FileContextActions {
        let isNetworkVolume = DirectorySizeVolumeFilter.isNetworkVolume(path: path)
        return FileContextActions(
            open: { openItem($0) },
            openInDetachedPreview: { openItem($0, openInDetachedPreview: true) },
            canOpenInDetachedPreview: { item in
                !item.isDirectory
                    && !item.isParentDirectoryEntry
                    && PreviewCapability.canLoadPreview(for: item)
            },
            openWith: FileOperations.openWith,
            openWithApplication: FileOperations.openWithApplication,
            cut: FileOperations.cut,
            copy: FileOperations.copy,
            copyFilename: FileOperations.copyFilename,
            copyPaths: FileOperations.copyPaths,
            delete: { items in
                let paths = items.map(\.id)
                FileOperations.delete(items) {
                    selection = []
                    loadItems(invalidatingPaths: paths)
                }
            },
            rename: { item in
                FileListFocusRegistry.activeTable?.beginRename(itemID: item.id)
            },
            showInfo: FileOperations.showInfo,
            showFinderInfo: FileOperations.showFinderInfo,
            canPaste: { destPath in
                pasteboardAvailability.canPaste(to: URL(fileURLWithPath: destPath))
            },
            paste: { destPath in
                FileOperations.paste(to: URL(fileURLWithPath: destPath), completion: finishPaste)
            },
            isFavorited: { FavoritesStore.shared.contains(path: $0.url.path) },
            addToFavorites: { FavoritesStore.shared.addDirectory(at: $0.url.path) },
            isInTrash: TrashLoader.isTrashPath(path),
            canEmptyTrash: TrashLoader.isTrashPath(path) && items.contains { !$0.isParentDirectoryEntry },
            emptyTrash: {
                FileOperations.emptyTrash {
                    selection = []
                    loadItems()
                }
            },
            putBack: { items in
                FileOperations.putBack(items) {
                    selection = []
                    loadItems()
                }
            },
            deleteImmediately: { items in
                let paths = items.map(\.id)
                FileOperations.deleteImmediately(items) {
                    selection = []
                    loadItems(invalidatingPaths: paths)
                }
            },
            openTerminal: { item in
                let directoryPath = item.isDirectory
                    ? item.url.path
                    : item.url.deletingLastPathComponent().path
                TerminalHelper.open(at: directoryPath)
            },
            openInNewWindow: { item in
                let directoryPath: String?
                if item.isParentDirectoryEntry {
                    directoryPath = FileItem.parentDirectoryURL(from: path)?.path
                } else if item.isDirectory, item.url.pathExtension.lowercased() != "app" {
                    directoryPath = item.url.path
                } else {
                    directoryPath = nil
                }
                guard let directoryPath else { return }
                externalFolderOpenCenter.requestOpenInNewWindow(directoryPath: directoryPath)
            },
            showRefresh: isNetworkVolume,
            refresh: { loadItems() },
            compress: { items in
                ArchiveOperations.compress(
                    items: items,
                    in: URL(fileURLWithPath: path)
                ) { _ in }
            },
            extractHere: { items in
                ArchiveOperations.extract(archives: items, mode: .here) { _ in }
            },
            extractTo: { items in
                ArchiveOperations.extractToPanel(archives: items) { _ in }
            },
            extractToDownloads: { items in
                ArchiveOperations.extract(archives: items, mode: .downloads) { _ in }
            },
            calculateFolderSizes: { items in
                calculateFolderSizesOnDemand(items)
            }
        )
    }

    private func calculateFolderSizesOnDemand(_ items: [FileItem]) {
        let paths = items
            .filter { $0.isDirectory && !$0.isParentDirectoryEntry && !$0.isApplicationBundle }
            .map(\.id)
        guard !paths.isEmpty else { return }
        let shouldShowHiddenFiles = showHiddenFiles
        Task {
            await DirectoryMetadataScheduler.scheduleDirectorySizesOnDemand(
                paths: paths,
                showHiddenFiles: shouldShowHiddenFiles
            )
        }
    }

    private func handleArchiveOperationCompleted(paths: [String], navigateIntoResult: Bool = false) {
        if navigateIntoResult, let first = paths.first {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: first, isDirectory: &isDirectory),
               isDirectory.boolValue {
                path = first
                selection = []
                return
            }
        }
        loadItems()
        if let first = paths.first {
            selection = [first]
        }
    }
    
    private func finishPaste(_ result: FileOperations.PasteCompletion) {
        insertListingItems(at: result.destinationURLs, inlineRenamePath: result.inlineRenameURL?.path)
    }

    private func insertListingItems(at urls: [URL], inlineRenamePath: String?) {
        if let inlineRenamePath {
            pendingInlineRenamePath = inlineRenamePath
        }
        selection = []
        PasteboardPasteAvailability.shared.refreshNow()
        DirectoryFSEventsMonitor.shared.noteUserInitiatedListingRefresh()

        guard !urls.isEmpty else { return }

        let currentPath = path
        let listingGeneration = loadGeneration
        let shouldShowHiddenFiles = showHiddenFiles
        let listingOptions = DirectoryListingOptions.forPath(currentPath)
        let sort = FileListPreferencesStore.shared.sort

        Task {
            let addedItems = await Task.detached(priority: .userInitiated) {
                (try? DirectoryListingIncrementalUpdate.loadFileItems(
                    at: urls,
                    showHiddenFiles: shouldShowHiddenFiles,
                    options: listingOptions
                )) ?? []
            }.value

            await MainActor.run {
                guard pathsReferToSameDirectory(currentPath, path),
                      listingGeneration == loadGeneration else { return }
                guard !addedItems.isEmpty else {
                    loadItems()
                    return
                }
                items = DirectoryListingIncrementalUpdate.merge(
                    adding: addedItems,
                    removing: [],
                    into: items,
                    sort: sort
                )
                applyPendingInlineRenameIfNeeded(loadedItems: items, for: currentPath)
                scheduleMetadataForInsertedFolders(addedItems, in: currentPath)
            }
        }
    }

    private func createNewFolder() {
        if isSecondaryPaneActive {
            createNewFolderInSecondaryPane()
            return
        }
        let alert = NSAlert()
        alert.messageText = L10n.Dialog.newFolderTitle
        alert.informativeText = L10n.Dialog.newFolderMessage
        
        let textField = KeyEquivalentTextFields.plain(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.placeholderString = L10n.Dialog.folderNamePlaceholder
        alert.accessoryView = textField
        
        alert.addButton(withTitle: L10n.Dialog.create)
        alert.addButton(withTitle: L10n.Action.cancel)
        
        alert.window.initialFirstResponder = textField
        
        if alert.runModal() == .alertFirstButtonReturn {
            let folderName = textField.stringValue
            
            if !folderName.isEmpty {
                let folderURL = URL(fileURLWithPath: path).appendingPathComponent(folderName)
                
                do {
                    try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: false)
                    OperationRecordingHub.record(.createDirectory(url: folderURL))
                    GitWorkingTreeRefreshCenter.notifyWorkingTreeMayHaveChanged(at: folderURL.path)
                    // 增量插入 + 抑制 FSEvents 回声，避免「刚创建就双击进入」时与全量 reload 叠车。
                    insertListingItems(at: [folderURL], inlineRenamePath: nil)
                } catch {
                    let errorAlert = NSAlert(error: error)
                    errorAlert.runModal()
                }
            }
        }
    }
    
    private func createNewFile() {
        if isSecondaryPaneActive {
            createNewFileInSecondaryPane()
            return
        }
        guard !TrashLoader.isTrashPath(path) else { return }

        let directoryURL = URL(fileURLWithPath: path)
        let fileURL = ArchiveOperations.uniqueNamedPath(
            name: L10n.File.defaultNewFileName,
            in: directoryURL
        )

        guard FileManager.default.createFile(atPath: fileURL.path, contents: Data()) else {
            let errorAlert = NSAlert()
            errorAlert.messageText = L10n.Dialog.cannotCreateFile
            errorAlert.informativeText = L10n.Dialog.cannotCreateFileMessage
            errorAlert.runModal()
            return
        }
        OperationRecordingHub.record(.createFile(url: fileURL))
        GitWorkingTreeRefreshCenter.notifyWorkingTreeMayHaveChanged(at: fileURL.path)
        insertListingItems(at: [fileURL], inlineRenamePath: fileURL.path)
    }

    // MARK: - Dual pane

    private var activePathBinding: Binding<String> {
        Binding(
            get: { activeBrowsePath },
            set: { newPath in
                navigateToDirectory(newPath)
            }
        )
    }

    // 右栏 selection Binding 改由 ExplorerActiveSelectionBindingLane 提供，避免 ContentView body 订选中。

    private func toggleActivePane() {
        guard isDualPaneActive else { return }
        activePaneID = activePaneID.other
        secondaryPane.fileListFocusToken &+= 1
        fileListFocusToken &+= 1
    }

    private func toggleDualPane() {
        // 禁用隐式动画，避免开关像「慢半拍」。
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if layout.isDualPaneEnabled {
                exitDualPane()
            } else {
                enterDualPane()
            }
        }
    }

    private func enterDualPane() {
        // 先亮双栏 UI，路径校验 / 列举 / FSEvents 放到下一帧，避免挡首帧。
        let remembered = layout.dualPaneSecondaryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let bootstrapPath = remembered.isEmpty ? path : remembered
        liveDualPaneSplitRatio = layout.dualPaneSplitRatio
        activePaneID = .primary
        if secondaryPane.path != bootstrapPath || secondaryPane.items.isEmpty {
            secondaryPane.adoptSnapshot(path: bootstrapPath, items: [], selection: [])
        }
        layout.isDualPaneEnabled = true

        let showHidden = showHiddenFiles
        let primaryPath = path
        DispatchQueue.main.async {
            self.prepareSecondaryPaneAfterEnter(
                rememberedPath: remembered,
                fallbackPath: primaryPath,
                showHiddenFiles: showHidden
            )
        }
    }

    private func prepareSecondaryPaneAfterEnter(
        rememberedPath: String,
        fallbackPath: String,
        showHiddenFiles: Bool
    ) {
        guard layout.isDualPaneEnabled else { return }
        let resolved: String = {
            guard !rememberedPath.isEmpty else { return fallbackPath }
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: rememberedPath, isDirectory: &isDirectory),
               isDirectory.boolValue {
                return rememberedPath
            }
            return fallbackPath
        }()
        if secondaryPane.path != resolved {
            secondaryPane.adoptSnapshot(path: resolved, items: [], selection: [])
        }
        if secondaryPane.items.isEmpty {
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
        }
        syncSecondaryFSEvents()
    }

    private func exitDualPane() {
        let secondaryWasActive = activePaneID == .secondary
        let secondaryPath = secondaryPane.path
        let secondaryItems = secondaryPane.items
        let secondarySelection = secondaryPane.selection
        let secondaryHistory = secondaryPane.pathNavigation

        // 先收起双栏，再迁移状态 / 释放，关闭同样即时。
        activePaneID = .primary
        layout.isDualPaneEnabled = false
        layout.dualPaneSecondaryPath = secondaryPath

        if secondaryWasActive {
            path = secondaryPath
            items = secondaryItems
            selection = secondarySelection
            pathNavigation = secondaryHistory
            fileListFocusToken &+= 1
        }

        DispatchQueue.main.async {
            self.secondaryFSEventsBridge.stop()
            self.secondaryPane.releaseResources()
            if secondaryWasActive {
                self.loadItems(clearingSelection: false, showsLoadingIndicator: false)
            }
        }
    }

    private func syncSecondaryFSEvents() {
        secondaryFSEventsBridge.update(
            secondaryPath: secondaryPane.path,
            primaryPath: path,
            isDualPaneEnabled: layout.isDualPaneEnabled
        ) {
            secondaryPane.loadItems(
                showHiddenFiles: showHiddenFiles,
                clearingSelection: false,
                showsLoadingIndicator: false
            )
        }
    }

    private func reloadActivePaneListing() {
        if isSecondaryPaneActive {
            secondaryPane.selection = []
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
        } else {
            selection = []
            loadItems()
        }
    }

    private func openItemInActivePane(_ item: FileItem) {
        if isSecondaryPaneActive {
            openItemInSecondaryPane(item, openInDetachedPreview: false)
        } else {
            openItem(item)
        }
    }

    private func openItemInSecondaryPane(_ item: FileItem, openInDetachedPreview: Bool) {
        activePaneID = .secondary
        if item.isParentDirectoryEntry {
            if let parent = FileItem.parentDirectoryURL(from: secondaryPane.path)?.path {
                secondaryPane.navigateToDirectory(parent)
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                syncSecondaryFSEvents()
            }
            return
        }
        if item.isDirectory, item.url.pathExtension.lowercased() != "app" {
            secondaryPane.navigateToDirectory(item.url.path)
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            syncSecondaryFSEvents()
            return
        }
        if openInDetachedPreview {
            ExplorerStandalonePreviewOpener.open(
                file: item,
                context: ExplorerStandalonePreviewOpener.Context(
                    hostWindowID: previewHostWindowID,
                    directoryPath: secondaryPane.path,
                    directoryItems: secondaryPane.items,
                    sortOrder: sortOrder,
                    showHiddenFiles: showHiddenFiles,
                    showPreviewPanel: layout.showPreview,
                    selectionContainsFile: { secondaryPane.selection.contains($0) },
                    openWindow: openWindow,
                    detachCoordinator: detachCoordinator
                )
            )
            return
        }
        FileOperations.open([item]) { navigated in
            secondaryPane.navigateToDirectory(navigated)
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            syncSecondaryFSEvents()
        }
    }

    private func handleSecondaryBlankDoubleClick() {
        switch blankDoubleClickAction {
        case .navigateToParent:
            if let parent = FileItem.parentDirectoryURL(from: secondaryPane.path)?.path {
                secondaryPane.navigateToDirectory(parent)
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                syncSecondaryFSEvents()
            }
        case .openTerminal:
            TerminalHelper.open(at: secondaryPane.path)
        }
    }

    private var primaryPaneChromeMenuItems: [ExplorerPaneChromeMenuItem] {
        dualPaneChromeMenuItems(for: .primary)
    }

    private var secondaryPaneChromeMenuItems: [ExplorerPaneChromeMenuItem] {
        dualPaneChromeMenuItems(for: .secondary)
    }

    private func dualPaneChromeMenuItems(for pane: ExplorerPaneID) -> [ExplorerPaneChromeMenuItem] {
        var items: [ExplorerPaneChromeMenuItem] = [
            ExplorerPaneChromeMenuItem(
                id: "swap",
                title: L10n.DualPane.swapPanes,
                action: swapDualPanePaths
            ),
            ExplorerPaneChromeMenuItem(
                id: "equalize",
                title: L10n.DualPane.equalize,
                action: {
                    liveDualPaneSplitRatio = 0.5
                    layout.equalizeDualPaneSplit()
                }
            ),
        ]
        let otherPath = pane == .primary ? secondaryPane.path : path
        items.append(
            ExplorerPaneChromeMenuItem(
                id: "open-other-here",
                title: L10n.DualPane.openOtherPath,
                action: {
                    if pane == .primary {
                        navigateToDirectory(otherPath)
                    } else {
                        secondaryPane.navigateToDirectory(otherPath)
                        secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                        syncSecondaryFSEvents()
                    }
                }
            )
        )
        let selectedFolder = selectedFolderPath(in: pane)
        if let selectedFolder {
            items.append(
                ExplorerPaneChromeMenuItem(
                    id: "open-in-other",
                    title: L10n.DualPane.openInOtherPane,
                    action: {
                        openPathInOtherPane(selectedFolder, from: pane)
                    }
                )
            )
        }
        return items
    }

    private func selectedFolderPath(in pane: ExplorerPaneID) -> String? {
        let sourceItems = pane == .primary ? items : secondaryPane.items
        let sourceSelection = pane == .primary ? selection : secondaryPane.selection
        let selected = FileItem.resolveSelection(ids: sourceSelection, from: sourceItems)
            .filter { !$0.isParentDirectoryEntry }
        guard let first = selected.first else { return nil }
        if first.isDirectory, first.url.pathExtension.lowercased() != "app" {
            return first.url.path
        }
        return first.url.deletingLastPathComponent().path
    }

    private func openPathInOtherPane(_ targetPath: String, from pane: ExplorerPaneID) {
        guard isDualPaneActive else { return }
        if pane == .primary {
            secondaryPane.navigateToDirectory(targetPath)
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            activePaneID = .secondary
            syncSecondaryFSEvents()
        } else {
            activePaneID = .primary
            navigateToDirectory(targetPath)
        }
    }

    private func swapDualPanePaths() {
        guard isDualPaneActive else { return }
        let primaryPath = path
        let primaryItems = items
        let primarySelection = selection
        let primaryHistory = pathNavigation
        let secondaryPath = secondaryPane.path
        let secondaryItems = secondaryPane.items
        let secondarySelection = secondaryPane.selection
        let secondaryHistory = secondaryPane.pathNavigation

        path = secondaryPath
        items = secondaryItems
        selection = secondarySelection
        pathNavigation = secondaryHistory
        fileListFocusToken &+= 1

        secondaryPane.adoptSnapshot(
            path: primaryPath,
            items: primaryItems,
            selection: primarySelection
        )
        secondaryPane.pathNavigation = primaryHistory
        layout.dualPaneSecondaryPath = secondaryPane.path
        syncSecondaryFSEvents()
    }

    private var secondaryFileContextActions: FileContextActions {
        var actions = fileContextActions
        actions.open = { openItemInSecondaryPane($0, openInDetachedPreview: false) }
        actions.openInDetachedPreview = { openItemInSecondaryPane($0, openInDetachedPreview: true) }
        actions.delete = { deleted in
            FileOperations.delete(deleted) {
                secondaryPane.selection = []
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            }
        }
        actions.deleteImmediately = { deleted in
            FileOperations.deleteImmediately(deleted) {
                secondaryPane.selection = []
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            }
        }
        actions.paste = { destPath in
            FileOperations.paste(to: URL(fileURLWithPath: destPath)) { _ in
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
            }
        }
        actions.emptyTrash = {
            FileOperations.emptyTrash {
                secondaryPane.selection = []
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            }
        }
        actions.putBack = { putBackItems in
            FileOperations.putBack(putBackItems) {
                secondaryPane.selection = []
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
            }
        }
        actions.refresh = {
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
        }
        actions.isInTrash = TrashLoader.isTrashPath(secondaryPane.path)
        actions.canEmptyTrash = TrashLoader.isTrashPath(secondaryPane.path)
            && secondaryPane.items.contains { !$0.isParentDirectoryEntry }
        actions.openInNewWindow = { item in
            let directoryPath: String?
            if item.isParentDirectoryEntry {
                directoryPath = FileItem.parentDirectoryURL(from: secondaryPane.path)?.path
            } else if item.isDirectory, item.url.pathExtension.lowercased() != "app" {
                directoryPath = item.url.path
            } else {
                directoryPath = nil
            }
            guard let directoryPath else { return }
            externalFolderOpenCenter.requestOpenInNewWindow(directoryPath: directoryPath)
        }
        return actions
    }

    private var secondaryBlankMenuActions: FileListBlankMenuActions {
        let panePath = secondaryPane.path
        let inTrash = TrashLoader.isTrashPath(panePath)
        let isNetworkVolume = DirectorySizeVolumeFilter.isNetworkVolume(path: panePath)
        let pasteDestination = URL(fileURLWithPath: panePath, isDirectory: true)
        let canPaste = !inTrash && pasteboardAvailability.canPaste(to: pasteDestination)
        return FileListBlankMenuActions(
            isEnabled: true,
            canGoBack: secondaryPane.canNavigateBack,
            goBack: {
                if secondaryPane.navigateBack() {
                    secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                    syncSecondaryFSEvents()
                }
            },
            canGoUp: FileItem.canNavigateUp(from: panePath),
            goUp: {
                if let parent = FileItem.parentDirectoryURL(from: panePath)?.path {
                    secondaryPane.navigateToDirectory(parent)
                    secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                    syncSecondaryFSEvents()
                }
            },
            canPaste: canPaste,
            paste: {
                FileOperations.paste(to: pasteDestination) { _ in
                    secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
                }
            },
            newFolder: {
                activePaneID = .secondary
                createNewFolderInSecondaryPane()
            },
            newFile: {
                activePaneID = .secondary
                createNewFileInSecondaryPane()
            },
            openTerminal: { TerminalHelper.open(at: panePath) },
            isInTrash: inTrash,
            canEmptyTrash: inTrash && secondaryPane.items.contains { !$0.isParentDirectoryEntry },
            showRefresh: isNetworkVolume,
            refresh: {
                secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
            },
            emptyTrash: {
                FileOperations.emptyTrash {
                    secondaryPane.selection = []
                    secondaryPane.loadItems(showHiddenFiles: showHiddenFiles)
                }
            }
        )
    }

    private func createNewFolderInSecondaryPane() {
        let alert = NSAlert()
        alert.messageText = L10n.Dialog.newFolderTitle
        alert.informativeText = L10n.Dialog.newFolderMessage
        let textField = KeyEquivalentTextFields.plain(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.placeholderString = L10n.Dialog.folderNamePlaceholder
        alert.accessoryView = textField
        alert.addButton(withTitle: L10n.Dialog.create)
        alert.addButton(withTitle: L10n.Action.cancel)
        alert.window.initialFirstResponder = textField
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let folderName = textField.stringValue
        guard !folderName.isEmpty else { return }
        let folderURL = URL(fileURLWithPath: secondaryPane.path).appendingPathComponent(folderName)
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: false)
            OperationRecordingHub.record(.createDirectory(url: folderURL))
            secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
            secondaryPane.selection = [folderURL.path]
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func createNewFileInSecondaryPane() {
        guard !TrashLoader.isTrashPath(secondaryPane.path) else { return }
        let directoryURL = URL(fileURLWithPath: secondaryPane.path)
        let fileURL = ArchiveOperations.uniqueNamedPath(
            name: L10n.File.defaultNewFileName,
            in: directoryURL
        )
        guard FileManager.default.createFile(atPath: fileURL.path, contents: Data()) else {
            let errorAlert = NSAlert()
            errorAlert.messageText = L10n.Dialog.cannotCreateFile
            errorAlert.informativeText = L10n.Dialog.cannotCreateFileMessage
            errorAlert.runModal()
            return
        }
        OperationRecordingHub.record(.createFile(url: fileURL))
        secondaryPane.loadItems(showHiddenFiles: showHiddenFiles, clearingSelection: false)
        secondaryPane.selection = [fileURL.path]
    }
}
private struct LeadingResizeDivider: NSViewRepresentable {
    var onResize: (CGFloat) -> Void
    var onDragEnded: (() -> Void)?
    
    func makeNSView(context: Context) -> ResizeDividerNSView {
        ResizeDividerNSView()
    }
    
    func updateNSView(_ nsView: ResizeDividerNSView, context: Context) {
        nsView.onResize = onResize
        nsView.onDragEnded = onDragEnded
    }
}
private struct HorizontalResizeDivider: NSViewRepresentable {
    @Binding var trailingWidth: CGFloat
    let minTrailingWidth: CGFloat
    let maxTrailingWidth: CGFloat
    var onDragEnded: (() -> Void)?
    
    func makeNSView(context: Context) -> ResizeDividerNSView {
        ResizeDividerNSView()
    }
    
    func updateNSView(_ nsView: ResizeDividerNSView, context: Context) {
        context.coordinator.configure(
            trailingWidth: $trailingWidth,
            minTrailingWidth: minTrailingWidth,
            maxTrailingWidth: maxTrailingWidth,
            onDragEnded: onDragEnded,
            view: nsView
        )
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    final class Coordinator {
        func configure(
            trailingWidth: Binding<CGFloat>,
            minTrailingWidth: CGFloat,
            maxTrailingWidth: CGFloat,
            onDragEnded: (() -> Void)?,
            view: ResizeDividerNSView
        ) {
            view.onResize = { delta in
                let newWidth = trailingWidth.wrappedValue - delta
                trailingWidth.wrappedValue = min(
                    max(newWidth, minTrailingWidth),
                    maxTrailingWidth
                )
            }
            view.onDragEnded = onDragEnded
        }
    }
}

/// 水平分隔条：布局只占 `visualWidth`，命中区 `hitWidth` 居中溢出并压在邻面板之上。
private enum HorizontalResizeDividerMetrics {
    static let visualWidth: CGFloat = PanelResizeHandleMetrics.visualExtent
    static let hitWidth: CGFloat = PanelResizeHandleMetrics.hitExtent
    static let hoverThickness: CGFloat = PanelResizeHandleMetrics.hoverThickness
}

private extension View {
    func horizontalResizeDividerChrome() -> some View {
        frame(width: HorizontalResizeDividerMetrics.hitWidth)
            .padding(
                .horizontal,
                -(HorizontalResizeDividerMetrics.hitWidth - HorizontalResizeDividerMetrics.visualWidth) / 2
            )
            .zIndex(1)
            .frame(maxHeight: .infinity)
    }

    /// 双栏中缝：视觉占位 1pt，拖拽命中区向两侧溢出，两栏内容贴线。
    func dualPaneSplitDividerChrome() -> some View {
        horizontalResizeDividerChrome()
    }
}

private final class ResizeDividerNSView: NSView {
    var onResize: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?
    private var lastMouseX: CGFloat?
    private var isHovered = false
    private var isDragging = false

    /// 叠在邻面板上时两侧必须透明，否则会盖住列表/预览内容。
    override var isOpaque: Bool { false }
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner as AnyObject === self {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.resizeLeftRight.set()
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(true)
        NSCursor.resizeLeftRight.set()
    }

    override func mouseExited(with event: NSEvent) {
        if !isDragging {
            setHovered(false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        lastMouseX = event.locationInWindow.x
        isDragging = true
        setHovered(true)
        NSCursor.resizeLeftRight.set()
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard let lastX = lastMouseX else { return }
        let currentX = event.locationInWindow.x
        let delta = currentX - lastX
        lastMouseX = currentX
        NSCursor.resizeLeftRight.set()
        onResize?(delta)
    }
    
    override func mouseUp(with event: NSEvent) {
        lastMouseX = nil
        isDragging = false
        let stillInside = bounds.contains(convert(event.locationInWindow, from: nil))
        setHovered(stillInside)
        if stillInside {
            NSCursor.resizeLeftRight.set()
        }
        onDragEnded?()
    }
    
    override func draw(_ dirtyRect: NSRect) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let idleThickness = PanelSeparatorStyle.hairlineThickness(for: scale)
        let thickness = (isHovered || isDragging)
            ? HorizontalResizeDividerMetrics.hoverThickness
            : idleThickness
        let lineX = floor((bounds.width - thickness) / 2 * scale) / scale
        let lineRect = NSRect(x: lineX, y: bounds.minY, width: thickness, height: bounds.height)
        PanelSeparatorStyle.fill(dirtyRect.intersection(lineRect), in: self)
    }

    private func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        needsDisplay = true
    }
}
