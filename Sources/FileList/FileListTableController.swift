import AppKit
import Foundation
import UniformTypeIdentifiers

/// NSTableView 数据源、列配置、排序与表头交互的统一控制器。
public final class FileListTableController: FileListContentController {
    /// 兼容旧调用；请优先使用 `FileListFocusRegistry.activeTable`。
    public static var shared: FileListTableController? {
        FileListFocusRegistry.activeTable
    }

    private(set) var scrollView: NSScrollView?
    private(set) var tableView: NSTableView?

    var mouseDownRow = -1
    var mouseDownHandledByDisclosureToggle = false
    /// Shift 范围选择的锚点行；普通单击时更新（与缩略图 `selectionAnchorItem` 对齐）。
    var selectionAnchorRow: Int?
    var dropHighlightRow: Int?
    var hoverHighlightRow: Int?
    var _rowHoverHighlightEnabled = false
    var pendingRenameRow = -1
    var pendingRenameItemID: String?
    var skipRenameArmOnCurrentMouseUp = false
    /// 重命名进行中收到的最新 listing；改名结束后再应用，避免刷新拆掉输入框或自动提交默认名。
    private var deferredRowsWhileRenaming: [FileListRow]?
    /// 非选中标签期间积压的 listing；切回该标签时再应用到 NSTableView。
    private var suspendedInactiveListing: (
        rows: [FileListRow],
        interaction: FileListTableInteraction,
        useIconPreview: Bool,
        rowHoverHighlight: Bool
    )?
    /// 是否曾挂到过 NSWindow。关窗后 window 变 nil 时必须当非选中，避免孤儿控制器继续吃刷新。
    private var hasEverHadWindow = false
    private var isDismantled = false

    /// 宿主窗是否为当前选中标签；仅「尚未挂过 window 的首帧」视为可更新。
    public var isInSelectedTabWindow: Bool {
        if isDismantled { return false }
        let window = tableView?.window ?? scrollView?.window
        if let window {
            hasEverHadWindow = true
            return FileListFocusRegistry.isSelectedTabWindow(window)
        }
        return !hasEverHadWindow
    }

    var columnResizeObserver: NSObjectProtocol?
    var columnMoveObserver: NSObjectProtocol?
    var scrollBoundsObserver: NSObjectProtocol?
    var memoryPressureObserver: NSObjectProtocol?
    var windowDidBecomeKeyObserver: NSObjectProtocol?
    var widthSaveWorkItem: DispatchWorkItem?
    var paddingAfterResizeWorkItem: DispatchWorkItem?
    var isApplyingColumnLayout = false
    var isUpdatingPaddingColumn = false
    var pendingPaddingLayout = false
    var lastColumnStructureToken = ""
    var lastFillLayoutRowCount = -1
    var lastFillLayoutClipHeight: CGFloat = -1
    var lastFillLayoutClipWidth: CGFloat = -1
    var pendingScrollToTop = false
    var contentBackgroundMaxX: CGFloat = 0

    var useIconPreview = false
    let thumbnailGenerator = ThumbnailGenerator.shared
    var visibleIconPreviewLoadWorkItem: DispatchWorkItem?
    /// 列表刷新时递增，作废尚未跑完的分批图标预览，避免用过期行号访问 NSTableView。
    var iconPreviewLoadGeneration = 0

    let userResizing = NSTableColumn.ResizingOptions(rawValue: 1 << 1)

    public override init() {
        super.init()
        FileListFocusRegistry.register(self)
    }

    deinit {
        // unregister 应在 dismantleNSView（主线程）完成；此处仅兜底卸观察者。
        tearDownObservers()
    }

    /// `NSViewRepresentable.dismantleNSView` 调用：从注册表移除并断开 SwiftUI 绑定。
    public func prepareForDismantle() {
        guard !isDismantled else { return }
        isDismantled = true
        FileListFocusRegistry.unregister(self)
        tearDownObservers()
        clearHostBindings()
        suspendedInactiveListing = nil
        deferredRowsWhileRenaming = nil
        visibleIconPreviewLoadWorkItem?.cancel()
        visibleIconPreviewLoadWorkItem = nil
        widthSaveWorkItem?.cancel()
        widthSaveWorkItem = nil
        paddingAfterResizeWorkItem?.cancel()
        paddingAfterResizeWorkItem = nil
    }

    // MARK: - Setup

    public func makeScrollView() -> NSScrollView {
        let tableView = FileListTableView()
        tableView.interactionController = self
        tableView.style = .fullWidth
        tableView.rowHeight = 22
        tableView.intercellSpacing = NSSize(width: 6, height: 0)
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(handleDoubleClick(_:))
        FileListDragDropRegistration.registerDragTypes(on: tableView)
        FileListDragDropRegistration.configureSourceMasks(on: tableView)

        let header = FileListTableHeaderView()
        header.clickHandler = self
        tableView.headerView = header

        for columnID in FileListColumnID.allCases {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(columnID.rawValue))
            column.title = columnID.headerTitle
            column.headerCell = FileListSortableHeaderCell(title: columnID.headerTitle)
            column.minWidth = columnID.minWidth
            column.maxWidth = columnID.maxWidth
            column.resizingMask = userResizing
            tableView.addTableColumn(column)
        }
        tableView.addTableColumn(FileListPaddingColumn.makeColumn())

        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = tableView

        self.tableView = tableView
        self.scrollView = scrollView

        tableView.installRowHoverTrackingIfNeeded()
        installObservers()
        ensureTableViewFillsClipViewIfNeeded()
        return scrollView
    }

    public func update(
        rows: [FileListRow],
        interaction: FileListTableInteraction,
        selectionGet: @escaping () -> Set<String>,
        selectionSet: @escaping (Set<String>) -> Void,
        preferencesStore: FileListPreferencesStore,
        useIconPreview: Bool = false,
        rowHoverHighlight: Bool = false
    ) {
        bindUpdateContext(
            interaction: interaction,
            selectionGet: selectionGet,
            selectionSet: selectionSet,
            preferencesStore: preferencesStore
        )
        (tableView as? FileListTableView)?.servicesRequestor = interaction.servicesRequestor

        // 后台标签仍会收到 SwiftUI updateNSView；延后重活，避免多标签时主线程被 N 份列表拖垮。
        // 但注释/标签等「身份不变、内容变了」的补丁必须立刻上屏（属性窗为 key 时浏览窗不是 selected）。
        guard isInSelectedTabWindow else {
            suspendedInactiveListing = (
                rows: rows,
                interaction: interaction,
                useIconPreview: useIconPreview,
                rowHoverHighlight: rowHoverHighlight
            )
            applyContentOnlyMetadataIfNeeded(rows: rows)
            return
        }
        suspendedInactiveListing = nil

        let iconPreviewChanged = self.useIconPreview != useIconPreview
        self.useIconPreview = useIconPreview
        if iconPreviewChanged && !useIconPreview {
            thumbnailGenerator.cancelInFlightRequests()
        }
        rowHoverHighlightEnabled = rowHoverHighlight
        syncRowHoverTrackingEnabled()

        let structureToken = columnStructureToken(from: preferencesStore.configuration)
        let columnStructureChanged = structureToken != lastColumnStructureToken
        if columnStructureChanged {
            lastColumnStructureToken = structureToken
            applyColumnLayout(from: preferencesStore.configuration, full: true)
        }
        // 内联改名中：不刷新、不自动提交，等用户回车或主动失焦。
        if isRenaming {
            deferredRowsWhileRenaming = rows
            consumePendingRenameIfNeeded()
            return
        }
        deferredRowsWhileRenaming = nil

        // Phase B：listing/搜索/排序未变时跳过排序与 reload，只对账选中。
        if !iconPreviewChanged,
           !columnStructureChanged,
           isListingFingerprintUnchanged(
            rows: rows,
            interaction: interaction,
            sort: preferencesStore.sort
           ) {
            syncSelectionToTable()
            return
        }

        let directoryChanged = noteDirectoryPathForListingUpdate()
        let previousDisplayRows = displayRows
        let plan = prepareListingUpdate(
            rows: rows,
            metadataProviders: .init(
                directorySize: directorySizeDisplay,
                directoryItemCount: nil
            )
        )
        if plan.listingChanged || plan.orderChanged || plan.searchChanged {
            invalidatePendingIconPreviewLoads()
        }
        if plan.listingChanged {
            thumbnailGenerator.cancelInFlightRequests()
            thumbnailGenerator.clearMemoryCache()
        }

        let newDisplay = plan.sortedDisplayRows
        let sizeOnlyChanged = !plan.orderChanged
            && !plan.searchChanged
            && !plan.listingChanged
            && newDisplay.count == previousDisplayRows.count
            && zip(newDisplay, previousDisplayRows).allSatisfy { $0.hasSameStaticContent(as: $1) }
            && zip(newDisplay, previousDisplayRows).contains { $0.size != $1.size || $0.sizeDisplay != $1.sizeDisplay }
        // 换目录或搜索过滤变化时滚到顶部；同目录改名/增删等刷新必须保留纵向滚动。
        let shouldScrollListingToTop = plan.listingChanged && (directoryChanged || plan.searchChanged)

        if plan.displayUnchanged {
            if iconPreviewChanged {
                invalidateRowHoverHighlightState()
                FileListTableAnimations.performWithoutAnimation {
                    tableView?.reloadData()
                }
            }
            // Reveal 等同目录再次定位：listing 未变也要同步选中并滚入可视区。
            syncSelectionToTable(scrollIntoView: true)
            scheduleVisibleDirectoryPathsNotify(debounce: 0.15)
            if useIconPreview {
                scheduleVisibleIconPreviewLoad()
            }
            consumePendingRenameIfNeeded()
            return
        }

        let sort = preferencesStore.sort
        if iconPreviewChanged || plan.orderChanged || plan.searchChanged || plan.listingChanged {
            // reload / 选中同步前丢掉悬停行号，避免 selectionDidChange 用旧 index 取 rowView 崩溃。
            invalidateRowHoverHighlightState()
        }
        if iconPreviewChanged {
            lastFillLayoutRowCount = -1
            FileListTableAnimations.performWithoutAnimation {
                tableView?.reloadData()
            }
        } else if plan.orderChanged || plan.searchChanged {
            lastFillLayoutRowCount = -1
            FileListTableAnimations.performWithoutAnimation {
                if plan.orderChanged && !plan.searchChanged && !plan.listingChanged {
                    reloadDataPreservingVisibleRowAnchor(previousRows: previousDisplayRows)
                } else if plan.listingChanged && !shouldScrollListingToTop {
                    reloadDataPreservingScrollOffset()
                } else {
                    tableView?.reloadData()
                }
                updateSortIndicators(for: sort)
                if shouldScrollListingToTop {
                    pendingScrollToTop = true
                    scrollToTop()
                }
            }
        } else if sizeOnlyChanged {
            reloadSizeColumnPreservingScroll()
        } else if !plan.displayUnchanged {
            // 同目录下注释/标签等字段变更：身份未变，但仍需刷新单元格。
            FileListTableAnimations.performWithoutAnimation {
                reloadDataPreservingScrollOffset()
            }
        }
        updateSortIndicators(for: sort)

        schedulePaddingColumnLayout()
        if plan.orderChanged || plan.searchChanged || plan.listingChanged {
            // 换目录 / 搜索后把选中滚入可视区；同目录刷新（改名等）保持用户当前滚动位置。
            syncSelectionToTable(scrollIntoView: shouldScrollListingToTop || plan.searchChanged)
        }
        if plan.quickSearchChanged {
            refreshVisibleNameLabels()
            // 须在 updateNSView 之外同步选中，否则 SwiftUI 可能忽略 selection 更新，预览面板不刷新。
            scheduleQuickSearchMatchFocus()
        }
        scheduleVisibleDirectoryPathsNotify(debounce: 0.15)
        if useIconPreview {
            scheduleVisibleIconPreviewLoad()
        }
        consumePendingRenameIfNeeded()
    }

    /// 标签重新成为 key 时：应用后台积压的 listing，或至少补一次可见区元数据通知。
    func flushSuspendedListingIfNeeded() {
        guard isInSelectedTabWindow else { return }
        guard let suspended = suspendedInactiveListing,
              let selectionGet,
              let selectionSet,
              let preferencesStore else {
            scheduleVisibleDirectoryPathsNotify(debounce: 0.05)
            return
        }
        // 关属性窗回到浏览窗时：用当前表里已补丁的注释/标签合并进挂起 listing，避免旧空值冲掉。
        let mergedRows = mergeSuspendedRowsPreservingFinderMetadata(
            suspended.rows,
            preserving: displayRows
        )
        suspendedInactiveListing = nil
        update(
            rows: mergedRows,
            interaction: suspended.interaction,
            selectionGet: selectionGet,
            selectionSet: selectionSet,
            preferencesStore: preferencesStore,
            useIconPreview: suspended.useIconPreview,
            rowHoverHighlight: suspended.rowHoverHighlight
        )
    }

    private func mergeSuspendedRowsPreservingFinderMetadata(
        _ suspendedRows: [FileListRow],
        preserving currentRows: [FileListRow]
    ) -> [FileListRow] {
        guard !currentRows.isEmpty else { return suspendedRows }
        var currentByID: [String: FileListRow] = [:]
        currentByID.reserveCapacity(currentRows.count)
        for row in currentRows {
            currentByID[DirectoryListingPathNormalization.canonicalPath(row.id)] = row
        }
        return suspendedRows.map { row in
            let key = DirectoryListingPathNormalization.canonicalPath(row.id)
            guard let current = currentByID[key] else { return row }
            return mergeFinderMetadata(old: current, fresh: row)
        }
    }

    /// 属性窗写完注释/标签后直接补丁可见行，不依赖 key 窗 / SwiftUI update 路径。
    @discardableResult
    public func patchFinderMetadata(
        path: String,
        comment: String?,
        tagsDisplay: String?
    ) -> Bool {
        let targets = pathMatchKeys(for: path)
        guard !targets.isEmpty else { return false }

        var changedIndexes = IndexSet()
        var anyChanged = false

        sourceRows = sourceRows.map { row in
            guard pathMatchKeys(for: row.id).contains(where: targets.contains) else { return row }
            let next = row.withFinderMetadata(comment: comment, tagsDisplay: tagsDisplay)
            if next != row { anyChanged = true }
            return next
        }

        displayRows = displayRows.enumerated().map { index, row in
            guard pathMatchKeys(for: row.id).contains(where: targets.contains) else { return row }
            let next = row.withFinderMetadata(comment: comment, tagsDisplay: tagsDisplay)
            if next != row {
                anyChanged = true
                changedIndexes.insert(index)
            }
            return next
        }

        if let suspended = suspendedInactiveListing {
            let patched = suspended.rows.map { row -> FileListRow in
                guard pathMatchKeys(for: row.id).contains(where: targets.contains) else { return row }
                return row.withFinderMetadata(comment: comment, tagsDisplay: tagsDisplay)
            }
            suspendedInactiveListing = (
                rows: patched,
                interaction: suspended.interaction,
                useIconPreview: suspended.useIconPreview,
                rowHoverHighlight: suspended.rowHoverHighlight
            )
        }

        guard anyChanged else { return false }
        lastListingContentHash = FileListListingSignature.contentHash(for: sourceRows)
        reloadCommentAndTagsColumns(rows: changedIndexes)
        return true
    }

    private func applyContentOnlyMetadataIfNeeded(rows: [FileListRow]) {
        let identitySame = FileListListingSignature.hash(for: rows) == lastListingSignatureHash
        let contentChanged = FileListListingSignature.contentHash(for: rows) != lastListingContentHash
        guard identitySame, contentChanged, !sourceRows.isEmpty, rows.count == sourceRows.count else { return }

        var byID: [String: FileListRow] = [:]
        byID.reserveCapacity(rows.count)
        for row in rows {
            byID[DirectoryListingPathNormalization.canonicalPath(row.id)] = row
        }

        var changedIndexes = IndexSet()
        sourceRows = sourceRows.map { old in
            let key = DirectoryListingPathNormalization.canonicalPath(old.id)
            guard let fresh = byID[key] else { return old }
            return mergeFinderMetadata(old: old, fresh: fresh)
        }
        displayRows = displayRows.enumerated().map { index, old in
            let key = DirectoryListingPathNormalization.canonicalPath(old.id)
            guard let fresh = byID[key] else { return old }
            let next = mergeFinderMetadata(old: old, fresh: fresh)
            if next != old { changedIndexes.insert(index) }
            return next
        }
        lastListingContentHash = FileListListingSignature.contentHash(for: sourceRows)
        reloadCommentAndTagsColumns(rows: changedIndexes)
    }

    /// 空注释/标签不得覆盖内存里已有的非空值（属性窗补丁后、SwiftUI 又推来旧行时）。
    private func mergeFinderMetadata(old: FileListRow, fresh: FileListRow) -> FileListRow {
        let comment: String? = {
            if !fresh.comment.isEmpty { return fresh.comment }
            if !old.comment.isEmpty { return old.comment }
            return fresh.comment
        }()
        let tagsDisplay: String? = {
            if !fresh.tagsDisplay.isEmpty { return fresh.tagsDisplay }
            if !old.tagsDisplay.isEmpty { return old.tagsDisplay }
            return fresh.tagsDisplay
        }()
        return old.withFinderMetadata(comment: comment, tagsDisplay: tagsDisplay)
    }

    private func reloadCommentAndTagsColumns(rows: IndexSet) {
        guard let tableView, !rows.isEmpty else {
            if !displayRows.isEmpty {
                FileListTableAnimations.performWithoutAnimation {
                    reloadDataPreservingScrollOffset()
                }
            }
            return
        }
        guard let scrollView else {
            tableView.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns))
            return
        }
        let clipView = scrollView.contentView
        let savedOrigin = clipView.bounds.origin
        var columnIndexes = IndexSet()
        for (index, column) in tableView.tableColumns.enumerated() {
            guard let id = FileListColumnID(rawValue: column.identifier.rawValue) else { continue }
            if id == .comment || id == .tags {
                columnIndexes.insert(index)
            }
        }
        FileListTableAnimations.performWithoutAnimation {
            if columnIndexes.isEmpty {
                tableView.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns))
            } else {
                tableView.reloadData(forRowIndexes: rows, columnIndexes: columnIndexes)
            }
            clipView.bounds.origin = savedOrigin
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    private func pathMatchKeys(for path: String) -> Set<String> {
        let standardized = DirectoryListingPathNormalization.nfcStandardized(path)
        let canonical = DirectoryListingPathNormalization.canonicalPath(path)
            .precomposedStringWithCanonicalMapping
        return Set([path, standardized, canonical].filter { !$0.isEmpty })
    }

    func clearDeferredListingUpdateWhileRenaming() {
        deferredRowsWhileRenaming = nil
    }

    /// Esc 取消改名后补上期间被推迟的 listing，避免列表与磁盘脱节。
    func applyDeferredListingUpdateAfterRenameIfNeeded() {
        guard let rows = deferredRowsWhileRenaming else { return }
        deferredRowsWhileRenaming = nil
        guard !isRenaming else { return }
        guard let preferencesStore, let selectionGet, let selectionSet else { return }
        update(
            rows: rows,
            interaction: interaction,
            selectionGet: selectionGet,
            selectionSet: selectionSet,
            preferencesStore: preferencesStore,
            useIconPreview: useIconPreview,
            rowHoverHighlight: rowHoverHighlightEnabled
        )
    }

    public func scheduleRenameAfterListingUpdate(itemID: String) {
        pendingRenameItemID = itemID
    }

    private func consumePendingRenameIfNeeded() {
        guard let itemID = pendingRenameItemID else { return }
        pendingRenameItemID = nil
        DispatchQueue.main.async { [weak self] in
            self?.beginRename(itemID: itemID)
        }
    }

    func finishPointerInteractionIfNeeded() {
        if pendingRenameRow >= 0 {
            let row = pendingRenameRow
            pendingRenameRow = -1
            beginRename(row: row)
        }
        collapseMultiSelectionToClickedRowIfNeeded()
        mouseDownEvent = nil
        mouseDownRow = -1
        mouseDownLocation = nil
        mouseDownCanStartFileDrag = false
        mouseDownDragSelectionIDs = []
        blankDragSelecting = false
        pendingCollapseMultiSelectionOnMouseUp = false
        flushPendingDirectorySizeRefreshIfNeeded()
    }

    /// 多选时普通单击已选项：松开且未拖拽则只保留点击行（与 Finder 一致）。
    private func collapseMultiSelectionToClickedRowIfNeeded() {
        guard pendingCollapseMultiSelectionOnMouseUp else { return }
        pendingCollapseMultiSelectionOnMouseUp = false
        guard let tableView else { return }
        let row = mouseDownRow
        guard row >= 0, row < displayRows.count else { return }
        let flags = mouseDownEvent?.modifierFlags ?? []
        guard FileListInteractionCoordinator.shouldCollapseMultiSelectionOnMouseUp(
            selectedCount: tableView.selectedRowIndexes.count,
            clickedIsSelected: tableView.selectedRowIndexes.contains(row),
            didDragDuringPointerSession: dragSessionActive,
            modifierFlags: flags
        ) else { return }

        selectionAnchorRow = row
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        refreshVisibleRowContentClip()
    }

    func reloadSizeColumnPreservingScroll() {
        guard let tableView, let scrollView, !displayRows.isEmpty else { return }
        let clipView = scrollView.contentView
        let savedOrigin = clipView.bounds.origin

        FileListTableAnimations.performWithoutAnimation {
            if let sizeColumnIndex = sizeColumnIndex(in: tableView) {
                tableView.reloadData(
                    forRowIndexes: IndexSet(integersIn: 0..<displayRows.count),
                    columnIndexes: IndexSet(integer: sizeColumnIndex)
                )
            }
            clipView.bounds.origin = savedOrigin
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    func reloadDataPreservingVisibleRowAnchor(previousRows: [FileListRow]) {
        guard let tableView, !previousRows.isEmpty else {
            tableView?.reloadData()
            return
        }
        let visible = tableView.rows(in: tableView.visibleRect)
        let anchorRow = min(max(visible.location, 0), previousRows.count - 1)
        let anchorID = previousRows[anchorRow].id

        tableView.reloadData()

        guard let newRow = displayRows.firstIndex(where: { $0.id == anchorID }) else { return }
        tableView.scrollRowToVisible(newRow)
    }

    /// 同目录列举刷新：reload 后还原 clipView 偏移，避免改名等操作把列表弹回顶部。
    func reloadDataPreservingScrollOffset() {
        guard let tableView, let scrollView else {
            tableView?.reloadData()
            return
        }
        let clipView = scrollView.contentView
        let savedOrigin = clipView.bounds.origin
        tableView.reloadData()
        clipView.bounds.origin = savedOrigin
        scrollView.reflectScrolledClipView(clipView)
    }

    override func visibleDirectoryPaths() -> [String] {
        guard let tableView else { return [] }
        let visible = tableView.rows(in: tableView.visibleRect)
        guard visible.length > 0 else { return [] }
        var paths: [String] = []
        paths.reserveCapacity(visible.length)
        for row in visible.location..<(visible.location + visible.length) {
            let item = displayRows[row]
            guard item.isDirectory, !item.isParentDirectoryEntry else { continue }
            // 文件包不参与目录大小 / 子项数调度（见 DirectoryMetadataScheduler）。
            guard !FileListApplicationBundle.isBundle(path: item.iconPath) else { continue }
            paths.append(item.iconPath)
        }
        return paths
    }

    func refreshVisibleRowContentClip() {
        invalidateVisibleRowHighlights()
    }

    /// 列宽拖拽过程中强制重绘可见行（columnDidResize 仅在松开时触发）。
    func invalidateVisibleRowHighlights() {
        guard let tableView else { return }
        let dataWidth = dataColumnsTrailingX(in: tableView)
        contentBackgroundMaxX = dataWidth
        let visible = tableView.rows(in: tableView.visibleRect)
        guard visible.length > 0 else { return }
        let rowCount = min(displayRows.count, tableView.numberOfRows)
        for row in visible.location..<(visible.location + visible.length) {
            guard row >= 0, row < rowCount else { continue }
            if let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) as? FileListRowView {
                rowView.contentBackgroundMaxX = dataWidth
                rowView.needsDisplay = true
            } else {
                tableView.rowView(atRow: row, makeIfNecessary: false)?.needsDisplay = true
            }
        }
    }

    // MARK: - Sort

    func handleHeaderSortClick(columnID: FileListColumnID) {
        guard let preferencesStore else { return }
        var sort = preferencesStore.sort
        if sort.column == columnID {
            sort.ascending.toggle()
        } else {
            sort.column = columnID
            sort.ascending = FileListSortEngine.defaultAscending(for: columnID)
        }

        // 先完成本地排序与表头指示，再异步 publish 偏好。
        // 避免 @Published 同步触发整窗 SwiftUI 重建，拖慢点击响应。
        let previousRows = displayRows
        displayRows = FileListSortEngine.sorted(sourceRows, by: sort)
        lastAppliedSort = sort
        invalidateRowHoverHighlightState()
        FileListTableAnimations.performWithoutAnimation {
            reloadDataPreservingVisibleRowAnchor(previousRows: previousRows)
            updateSortIndicators(for: sort)
        }
        syncSelectionToTable()

        DispatchQueue.main.async {
            preferencesStore.updateSort(sort)
        }
    }

    func updateSortIndicators(for sort: FileListSortState) {
        guard let tableView else { return }
        for column in tableView.tableColumns {
            guard let columnID = FileListColumnID.from(column: column) else { continue }
            let title = columnID.headerTitle
            if let sortableHeaderCell = column.headerCell as? FileListSortableHeaderCell {
                sortableHeaderCell.baseTitle = title
                sortableHeaderCell.sortIndicator = (columnID == sort.column)
                    ? (sort.ascending ? "↑" : "↓")
                    : nil
                sortableHeaderCell.title = title
            } else if columnID == sort.column {
                column.headerCell.title = title + (sort.ascending ? " ↑" : " ↓")
            } else {
                column.headerCell.title = title
            }
        }
        tableView.headerView?.needsDisplay = true
    }

    @objc func handleDoubleClick(_ sender: NSTableView) {
        let row = sender.clickedRow
        guard row >= 0, row < displayRows.count else { return }
        let openInDetachedPreview = NSEvent.modifierFlags.contains(.option)
        onOpenRow?(FileListRowOpenIntent(
            row: displayRows[row],
            openInDetachedPreview: openInDetachedPreview
        ))
    }

    // MARK: - Selection

    /// ⌘A / 编辑菜单「全选」：选中当前可见文件（跳过 `..`），并写回 SwiftUI selection。
    public func selectAllVisibleRows() {
        guard let tableView else { return }
        var indexes = IndexSet()
        for (index, row) in displayRows.enumerated() where !row.isParentDirectoryEntry {
            indexes.insert(index)
        }
        FileListTableAnimations.performWithoutAnimation {
            tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        }
        syncSelectionFromTable(immediate: true)
    }

    /// - Parameter scrollIntoView: 为 true 时即使选中行未变也滚入可视区（Reveal / listing 重载后）。
    ///   默认 false：避免滚动列表时 `updateNSView` 对账反复把视口拉回选中行。
    public func syncSelectionToTable(scrollIntoView: Bool = false) {
        guard let tableView, selectionGet != nil, selectionSet != nil else { return }
        let selected = resolvedBindingSelection()
        let tableSelectedIDs = Set(
            tableView.selectedRowIndexes.compactMap { row -> String? in
                guard row >= 0, row < displayRows.count else { return nil }
                return displayRows[row].id
            }
        )
        // AppKit 刚点选、SwiftUI 尚未跟上：以表格为准，不要把高亮冲掉。
        if let pending = pendingSwiftUISelectionIDs, pending == tableSelectedIDs {
            return
        }
        if selected.isEmpty, !tableSelectedIDs.isEmpty {
            scheduleSelectionSet(tableSelectedIDs)
            return
        }
        var indexes = IndexSet()
        for (index, row) in displayRows.enumerated() where selected.contains(row.id) {
            indexes.insert(index)
        }
        let selectionIndexesChanged = tableView.selectedRowIndexes != indexes
        if selectionIndexesChanged {
            tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        }
        // 选中变化，或外部显式要求（Reveal / listing 变更）时才滚入可视区。
        // 快速搜索跳转走 applyQuickSearchMatchFocus，不依赖这里。
        if (selectionIndexesChanged || scrollIntoView), let first = indexes.first {
            tableView.scrollRowToVisible(first)
        }
    }

    private func scheduleQuickSearchMatchFocus() {
        DispatchQueue.main.async { [weak self] in
            self?.scrollToFirstQuickSearchMatchIfNeeded()
        }
    }

    override func applyQuickSearchMatchFocus(at row: Int) {
        guard let tableView, row >= 0, row < displayRows.count else { return }
        let matchedRowID = displayRows[row].id
        FileListTableAnimations.performWithoutAnimation {
            scrollQuickSearchMatchRowIntoView(row, in: tableView)
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        syncSelectionFromTable()
        interaction.onQuickSearchMatchSelected(matchedRowID)
    }

    private func scrollQuickSearchMatchRowIntoView(_ row: Int, in tableView: NSTableView) {
        let visibleRows = tableView.rows(in: tableView.visibleRect)
        guard visibleRows.length > 0 else {
            tableView.scrollRowToVisible(row)
            return
        }

        let visibleRange = visibleRows.location..<(visibleRows.location + visibleRows.length)
        let filterBarReserve = tableView.rowHeight * 2 + tableView.intercellSpacing.height
        let rowRect = tableView.rect(ofRow: row)
        let visibleRect = tableView.visibleRect

        if visibleRange.contains(row) {
            let hasFilterBarClearance = rowRect.maxY <= visibleRect.maxY - filterBarReserve
            let isNotClippedAtTop = rowRect.minY >= visibleRect.minY
            if hasFilterBarClearance && isNotClippedAtTop {
                return
            }
            if isNotClippedAtTop {
                let anchorRow = min(row + 2, max(0, displayRows.count - 1))
                tableView.scrollRowToVisible(anchorRow)
                return
            }
            tableView.scrollRowToVisible(row)
            return
        }

        if row < visibleRows.location {
            // 命中行在可视区上方（如 Tab 循环回到第一条）：滚到命中行本身，避免 +2 锚点把首行顶出视口。
            tableView.scrollRowToVisible(row)
            return
        }

        let anchorRow = min(row + 2, max(0, displayRows.count - 1))
        tableView.scrollRowToVisible(anchorRow)
    }

    func syncSelectionFromTable(immediate: Bool = false) {
        guard let tableView else { return }
        let ids = Set(
            tableView.selectedRowIndexes.compactMap { row -> String? in
                guard row >= 0, row < displayRows.count else { return nil }
                return displayRows[row].id
            }
        )
        let current = resolvedBindingSelection()
        guard current != ids else { return }
        if immediate {
            applySelectionSetNow(ids)
        } else {
            scheduleSelectionSet(ids)
        }
    }
}
