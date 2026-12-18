import AppKit
import Foundation
import UniformTypeIdentifiers

/// 缩略图网格的数据源、布局与选择控制器。
public final class FileListThumbnailController: FileListContentController {
    /// 兼容旧调用；请优先使用 `FileListFocusRegistry.activeThumbnail`。
    public static var shared: FileListThumbnailController? {
        FileListFocusRegistry.activeThumbnail
    }

    private(set) var collectionView: FileListThumbnailCollectionView?
    
    private var cellSize: CGFloat = FileListThumbnailMetrics.defaultCellSize
    
    private var scrollBoundsObserver: NSObjectProtocol?
    private var memoryPressureObserver: NSObjectProtocol?
    private var windowDidBecomeKeyObserver: NSObjectProtocol?
    private var visibleThumbnailLoadWorkItem: DispatchWorkItem?
    private var pendingDisplayRows: [FileListRow]?
    private var pendingCollectionUpdateWorkItem: DispatchWorkItem?
    private var isPerformingCollectionUpdate = false
    private var pendingCollectionReloadFull = false
    private var hasInstalledCollectionView = false
    private var preferWorkspaceIcons = false
    private var rowHoverHighlightEnabled = false
    private let thumbnailGenerator = ThumbnailGenerator.shared
    
    // Interaction state
    var mouseDownIndexPath: IndexPath?
    var pendingRenameIndexPath: IndexPath?
    var pendingRenameItemID: String?
    /// 重命名进行中收到的最新 listing；改名结束后再应用，避免刷新拆掉输入框或自动提交默认名。
    private var deferredRowsWhileRenaming: [FileListRow]?
    /// 非选中标签期间积压的 listing；切回该标签时再应用到 NSCollectionView。
    private var suspendedInactiveListing: (
        rows: [FileListRow],
        interaction: FileListTableInteraction,
        cellSize: CGFloat,
        preferWorkspaceIcons: Bool,
        rowHoverHighlight: Bool
    )?

    /// 是否曾挂到过 NSWindow。关窗后 window 变 nil 时必须当非选中，避免孤儿控制器继续吃刷新。
    private var hasEverHadWindow = false
    private var isDismantled = false

    /// 宿主窗是否为当前选中标签；仅「尚未挂过 window 的首帧」视为可更新。
    public var isInSelectedTabWindow: Bool {
        if isDismantled { return false }
        let window = collectionView?.window ?? scrollView?.window
        if let window {
            hasEverHadWindow = true
            return FileListFocusRegistry.isSelectedTabWindow(window)
        }
        return !hasEverHadWindow
    }

    var dropHighlightIndexPath: IndexPath?
    var pendingDropTargetIndexPath: IndexPath?
    var activeDragURLs: [URL]?
    var dropWasPerformed = false
    weak var activeDraggingSession: NSDraggingSession?
    var skipNextItemMouseUp = false
    /// Shift 范围选择的锚点（线性 item 索引）；普通单击时更新。
    var selectionAnchorItem: Int?
    var onCellSizeChange: ((CGFloat) -> Void)?
    
    private(set) var scrollView: NSScrollView?
    
    public override init() {
        super.init()
        FileListFocusRegistry.register(self)
    }
    
    deinit {
        tearDownObservers()
    }

    /// `NSViewRepresentable.dismantleNSView` 调用：从注册表移除并断开 SwiftUI 绑定。
    public func prepareForDismantle() {
        guard !isDismantled else { return }
        isDismantled = true
        FileListFocusRegistry.unregister(self)
        tearDownObservers()
        clearHostBindings()
        onCellSizeChange = nil
        suspendedInactiveListing = nil
        deferredRowsWhileRenaming = nil
        pendingDisplayRows = nil
        visibleThumbnailLoadWorkItem?.cancel()
        visibleThumbnailLoadWorkItem = nil
        pendingCollectionUpdateWorkItem?.cancel()
        pendingCollectionUpdateWorkItem = nil
    }
    
    // MARK: - Setup
    
    public func makeScrollView() -> NSScrollView {
        let collectionView = FileListThumbnailCollectionView()
        collectionView.interactionController = self
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.textBackgroundColor]
        collectionView.dataSource = self
        collectionView.delegate = self
        FileListDragDropRegistration.registerDragTypes(on: collectionView)
        FileListDragDropRegistration.configureSourceMasks(on: collectionView)
        collectionView.register(
            FileListThumbnailItem.self,
            forItemWithIdentifier: FileListThumbnailItem.identifier
        )
        
        applyGridLayout(to: collectionView, cellSize: cellSize)
        
        let scrollView = NSScrollView()
        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.borderType = .noBorder
        
        self.scrollView = scrollView
        self.collectionView = collectionView
        hasInstalledCollectionView = true
        installObservers()
        return scrollView
    }
    
    public func update(
        rows: [FileListRow],
        interaction: FileListTableInteraction,
        selectionGet: @escaping () -> Set<String>,
        selectionSet: @escaping (Set<String>) -> Void,
        preferencesStore: FileListPreferencesStore,
        cellSize: CGFloat,
        preferWorkspaceIcons: Bool = false,
        rowHoverHighlight: Bool = false
    ) {
        bindUpdateContext(
            interaction: interaction,
            selectionGet: selectionGet,
            selectionSet: selectionSet,
            preferencesStore: preferencesStore
        )
        collectionView?.servicesRequestor = interaction.servicesRequestor

        guard isInSelectedTabWindow else {
            suspendedInactiveListing = (
                rows: rows,
                interaction: interaction,
                cellSize: cellSize,
                preferWorkspaceIcons: preferWorkspaceIcons,
                rowHoverHighlight: rowHoverHighlight
            )
            return
        }
        suspendedInactiveListing = nil

        let preferIconsChanged = self.preferWorkspaceIcons != preferWorkspaceIcons
        self.preferWorkspaceIcons = preferWorkspaceIcons
        if preferIconsChanged {
            thumbnailGenerator.cancelInFlightRequests()
        }
        let hoverChanged = rowHoverHighlightEnabled != rowHoverHighlight
        rowHoverHighlightEnabled = rowHoverHighlight
        if hoverChanged, !rowHoverHighlight {
            refreshVisibleItemAppearance()
        }
        
        let normalizedCellSize = FileListThumbnailMetrics.steppedCellSize(from: cellSize)
        let cellSizeChanged = self.cellSize != normalizedCellSize
        if cellSizeChanged {
            self.cellSize = normalizedCellSize
            thumbnailGenerator.cancelInFlightRequests()
            if let collectionView {
                applyGridLayout(to: collectionView, cellSize: normalizedCellSize)
            }
        }

        // 内联改名中：不刷新、不自动提交，等用户回车或主动失焦。
        if isRenaming {
            deferredRowsWhileRenaming = rows
            consumePendingRenameIfNeeded()
            return
        }
        deferredRowsWhileRenaming = nil

        // Phase B：listing/搜索/排序未变时跳过集合 reload，只对账选中。
        if !preferIconsChanged,
           !cellSizeChanged,
           isListingFingerprintUnchanged(
            rows: rows,
            interaction: interaction,
            sort: preferencesStore.sort
           ) {
            syncSelectionToCollection()
            return
        }
        
        let directoryChanged = noteDirectoryPathForListingUpdate()
        let plan = prepareListingUpdate(
            rows: rows,
            metadataProviders: .init(
                directorySize: directorySizeDisplay,
                directoryItemCount: directoryItemCountDisplay
            )
        )
        if plan.listingChanged {
            thumbnailGenerator.cancelInFlightRequests()
            thumbnailGenerator.clearMemoryCache()
        }
        
        guard hasInstalledCollectionView else { return }
        
        if plan.orderChanged || plan.searchChanged || plan.listingChanged || cellSizeChanged {
            pendingDisplayRows = plan.sortedDisplayRows
            pendingCollectionReloadFull = plan.listingChanged || cellSizeChanged
            // 同目录改名/增删保留滚动；仅换目录或搜索过滤变化时滚到顶部。
            if plan.listingChanged && (directoryChanged || plan.searchChanged) {
                pendingScrollToTop = true
            }
            scheduleCollectionReload()
        } else if !plan.displayUnchanged {
            // 注释/标签等字段变更：身份未变，仍刷新缩略图格文案。
            pendingDisplayRows = plan.sortedDisplayRows
            pendingCollectionReloadFull = false
            scheduleCollectionReload()
        } else if plan.quickSearchChanged {
            scheduleQuickSearchRefresh()
        } else {
            scheduleVisibleDirectoryPathsNotify(debounce: 0.08)
        }
    }
    
    private func scheduleQuickSearchRefresh() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshVisibleItemAppearance()
            self.scrollToFirstQuickSearchMatchIfNeeded()
        }
    }
    
    private var pendingScrollToTop = false
    
    public func refreshDirectorySizeColumnIfNeeded(_ provider: DirectorySizeColumnProvider?) {
        // Host 常传 nil（尺寸由 AppKit bridge 推送）；勿清掉已有 closure，否则列举刷新后无法回填。
        guard let provider else {
            flushPendingDirectorySizeRefreshIfNeeded()
            return
        }
        directorySizeDisplay = provider.display
        guard isInSelectedTabWindow else { return }
        guard provider.revision != lastDirectorySizeRevision else {
            flushPendingDirectorySizeRefreshIfNeeded()
            return
        }
        lastDirectorySizeRevision = provider.revision
        applyDirectorySizeDisplayUpdates()
    }
    
    public func refreshDirectoryItemCountColumnIfNeeded(_ provider: DirectoryItemCountColumnProvider?) {
        directoryItemCountDisplay = provider?.display
        guard isInSelectedTabWindow else { return }
        guard let provider else { return }
        guard provider.revision != lastDirectoryItemCountRevision else {
            flushPendingDirectoryItemCountRefreshIfNeeded()
            return
        }
        lastDirectoryItemCountRevision = provider.revision
        applyDirectoryItemCountDisplayUpdates()
    }

    /// 标签重新成为 key 时：应用后台积压的 listing，或补一次可见区加载。
    func flushSuspendedListingIfNeeded() {
        guard isInSelectedTabWindow else { return }
        guard let suspended = suspendedInactiveListing,
              let selectionGet,
              let selectionSet,
              let preferencesStore else {
            scheduleVisibleDirectoryPathsNotify(debounce: 0.05)
            scheduleVisibleThumbnailLoad(coalesce: false)
            return
        }
        suspendedInactiveListing = nil
        update(
            rows: suspended.rows,
            interaction: suspended.interaction,
            selectionGet: selectionGet,
            selectionSet: selectionSet,
            preferencesStore: preferencesStore,
            cellSize: suspended.cellSize,
            preferWorkspaceIcons: suspended.preferWorkspaceIcons,
            rowHoverHighlight: suspended.rowHoverHighlight
        )
    }

    private func applyDirectorySizeDisplayUpdates() {
        guard let directorySizeDisplay else { return }
        if isUserPointerActive {
            pendingDirectorySizeRefresh = true
            return
        }
        pendingDirectorySizeRefresh = false
        let result = FileListDirectoryMetadataRefresh.applySizeDisplayUpdates(
            sourceRows: sourceRows,
            displayRows: displayRows,
            display: directorySizeDisplay
        )
        guard result.changed else { return }
        sourceRows = result.sourceRows
        displayRows = result.displayRows
        refreshVisibleItemAppearance()
    }

    private func applyDirectoryItemCountDisplayUpdates() {
        guard let directoryItemCountDisplay else { return }
        if isUserPointerActive {
            pendingDirectoryItemCountRefresh = true
            return
        }
        pendingDirectoryItemCountRefresh = false
        let result = FileListDirectoryMetadataRefresh.applyItemCountDisplayUpdates(
            sourceRows: sourceRows,
            displayRows: displayRows,
            display: directoryItemCountDisplay
        )
        guard result.changed else { return }
        sourceRows = result.sourceRows
        displayRows = result.displayRows
        refreshVisibleItemAppearance()
    }

    func flushPendingDirectoryItemCountRefreshIfNeeded() {
        guard pendingDirectoryItemCountRefresh else { return }
        applyDirectoryItemCountDisplayUpdates()
    }

    func flushPendingDirectorySizeRefreshIfNeeded() {
        guard pendingDirectorySizeRefresh else { return }
        applyDirectorySizeDisplayUpdates()
    }
    
    private func applyGridLayout(to collectionView: NSCollectionView, cellSize: CGFloat) {
        let layout = NSCollectionViewGridLayout()
        let size = NSSize(width: cellSize, height: cellSize)
        layout.minimumItemSize = size
        layout.maximumItemSize = size
        layout.minimumInteritemSpacing = FileListThumbnailMetrics.cellSpacing
        layout.minimumLineSpacing = FileListThumbnailMetrics.cellSpacing
        let inset = FileListThumbnailMetrics.contentInset
        layout.margins = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        collectionView.collectionViewLayout = layout
    }
    
    private func scrollToTop() {
        guard let scrollView, let collectionView else { return }
        let clipView = scrollView.contentView
        let topPoint = NSPoint(x: 0, y: max(0, collectionView.bounds.height - clipView.bounds.height))
        clipView.scroll(to: topPoint)
        scrollView.reflectScrolledClipView(clipView)
    }
    
    private var highlightText: String {
        interaction.quickSearchText.isEmpty ? interaction.searchText : interaction.quickSearchText
    }
    
    private var screenScale: CGFloat {
        collectionView?.window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
    }
    
    // MARK: - Collection updates (deferred to avoid layout reentrancy)
    
    private func scheduleCollectionReload() {
        pendingCollectionUpdateWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.performCollectionReload()
        }
        pendingCollectionUpdateWorkItem = work
        DispatchQueue.main.async(execute: work)
    }
    
    private func performCollectionReload() {
        guard let collectionView, !isPerformingCollectionUpdate else { return }
        isPerformingCollectionUpdate = true
        defer { isPerformingCollectionUpdate = false }
        
        // 改名进行中若仍有排队 reload：推迟 listing，勿动当前输入框。
        if isRenaming {
            if let pending = pendingDisplayRows {
                deferredRowsWhileRenaming = pending
                pendingDisplayRows = nil
            }
            pendingCollectionReloadFull = false
            pendingScrollToTop = false
            return
        }

        if let pendingDisplayRows {
            displayRows = pendingDisplayRows
            self.pendingDisplayRows = nil
        }

        let clipView = scrollView?.contentView
        let savedScrollOrigin = clipView?.bounds.origin
        let shouldRestoreScroll = !pendingScrollToTop

        if pendingCollectionReloadFull {
            collectionView.reloadData()
        } else {
            let indexPaths = Set(displayRows.indices.map { IndexPath(item: $0, section: 0) })
            if indexPaths.isEmpty {
                collectionView.reloadData()
            } else {
                collectionView.reloadItems(at: indexPaths)
            }
        }
        pendingCollectionReloadFull = false
        syncSelectionIndexPathsOnly()
        
        if pendingScrollToTop {
            pendingScrollToTop = false
            // 有外部选中时滚到选中项，而不是顶到列表开头把选中滚出视野。
            if !scrollSelectionIntoViewIfNeeded() {
                scrollToTop()
            }
        } else if shouldRestoreScroll, let scrollView, let clipView, let savedScrollOrigin {
            // 同目录刷新（改名等）保持纵向滚动位置。
            clipView.bounds.origin = savedScrollOrigin
            scrollView.reflectScrolledClipView(clipView)
        }
        // 普通 reload 不再强制滚回选中项，否则用户滚动后会被后续刷新拉回去。
        // 快速搜索跳转走 applyQuickSearchMatchFocus。
        
        scheduleVisibleThumbnailLoad()
        scheduleVisibleDirectoryPathsNotify(debounce: 0.08)
        consumePendingRenameIfNeeded()
    }

    @discardableResult
    private func scrollSelectionIntoViewIfNeeded() -> Bool {
        guard let collectionView, let selectionGet else { return false }
        let selected = selectionGet()
        guard !selected.isEmpty else { return false }
        guard let index = displayRows.firstIndex(where: { selected.contains($0.id) }) else {
            return false
        }
        let indexPath = IndexPath(item: index, section: 0)
        collectionView.scrollToItems(
            at: [indexPath],
            scrollPosition: [.centeredVertically]
        )
        return true
    }

    func clearDeferredListingUpdateWhileRenaming() {
        deferredRowsWhileRenaming = nil
    }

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
            cellSize: cellSize,
            preferWorkspaceIcons: preferWorkspaceIcons,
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
    
    // MARK: - Thumbnails
    
    /// - Parameter coalesce: `true` 时短延迟合并滚动连发；`false` 时下一帧立即加载（如窗成为 key）。
    private func scheduleVisibleThumbnailLoad(coalesce: Bool = true) {
        visibleThumbnailLoadWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.loadVisibleThumbnails()
        }
        visibleThumbnailLoadWorkItem = work
        if coalesce {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: work)
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
    
    private static let visibleThumbnailBatchSize = 8
    
    private func loadVisibleThumbnails() {
        guard let collectionView, !isPerformingCollectionUpdate else { return }
        let indexPaths = collectionView.indexPathsForVisibleItems().sorted { $0.item < $1.item }
        loadThumbnailBatch(indexPaths: indexPaths, startIndex: 0)
    }
    
    private func loadThumbnailBatch(indexPaths: [IndexPath], startIndex: Int) {
        guard let collectionView, !isPerformingCollectionUpdate else { return }
        let end = min(startIndex + Self.visibleThumbnailBatchSize, indexPaths.count)
        for index in startIndex..<end {
            let indexPath = indexPaths[index]
            guard let item = collectionView.item(at: indexPath) as? FileListThumbnailItem,
                  indexPath.item >= 0,
                  indexPath.item < displayRows.count else { continue }
            let row = displayRows[indexPath.item]
            guard item.representedRowID == row.id, !item.hasLoadedContent else { continue }
            enqueueThumbnailLoad(for: item, row: row)
        }
        guard end < indexPaths.count else { return }
        DispatchQueue.main.async { [weak self] in
            self?.loadThumbnailBatch(indexPaths: indexPaths, startIndex: end)
        }
    }
    
    /// 仅配置占位与选中态；磁盘缓存命中由 `enqueueThumbnailLoad` 异步回填。
    private func prepareThumbnailItem(_ item: FileListThumbnailItem, row: FileListRow) {
        _ = item.beginLoad(for: row.id)
        
        let memoryCached = thumbnailGenerator.memoryCachedImage(for: row, cellSize: cellSize)
        let placeholder: NSImage
        if let cached = memoryCached {
            placeholder = cached.isThumbnail
                ? cached.image
                : FileListThumbnailMetrics.scaledIcon(cached.image, cellSize: cellSize)
        } else {
            placeholder = thumbnailGenerator.instantPlaceholder(
                for: row,
                cellSize: cellSize,
                screenScale: screenScale
            )
        }
        
        item.configure(
            row: row,
            isSelected: isRowSelected(row.id),
            highlightText: highlightText,
            placeholderImage: placeholder,
            cellSize: cellSize,
            isCut: isCutItem(row)
        )
        item.setRowHoverHighlightEnabled(rowHoverHighlightEnabled)
        item.setHoverChangeHandler { [weak self] row, anchor in
            self?.notifyHoverRowChange(item: row, anchor: anchor)
        }
        
        if let cached = memoryCached {
            let displayImage = cached.isThumbnail
                ? cached.image
                : FileListThumbnailMetrics.scaledIcon(cached.image, cellSize: cellSize)
            item.applyLoadedImage(displayImage, isThumbnail: cached.isThumbnail, animated: false)
        }
    }
    
    private func enqueueThumbnailLoad(for item: FileListThumbnailItem, row: FileListRow) {
        if row.isParentDirectoryEntry {
            let icon = thumbnailGenerator.instantPlaceholder(
                for: row,
                cellSize: cellSize,
                screenScale: screenScale
            )
            item.applyLoadedImage(icon, isThumbnail: false, animated: false)
            return
        }

        if preferWorkspaceIcons {
            let icon = FileListWorkspaceIconCache.icon(forPath: row.iconPath)
            let scaled = FileListThumbnailMetrics.scaledIcon(icon, cellSize: cellSize)
            item.applyLoadedImage(scaled, isThumbnail: false, animated: false)
            return
        }
        
        let token = item.loadToken
        thumbnailGenerator.load(
            for: row,
            cellSize: cellSize,
            screenScale: screenScale
        ) { [weak item] delivery in
            guard let item else { return }
            guard item.loadToken == token, item.representedRowID == row.id else { return }
            switch delivery {
            case .thumbnail(let image):
                item.applyLoadedImage(image, isThumbnail: true, animated: true)
            case .icon(let image):
                item.applyLoadedImage(image, isThumbnail: false, animated: false)
            }
        }
    }
    
    private func isRowSelected(_ rowID: String) -> Bool {
        effectiveSelectionIDs().contains(rowID)
    }

    private func isCutItem(_ row: FileListRow) -> Bool {
        !row.isParentDirectoryEntry
            && FileListCutAppearance.isCutItem(id: row.id, cutItemIDs: interaction.cutItemIDs)
    }
    
    func refreshVisibleItemAppearance() {
        guard let collectionView, !isPerformingCollectionUpdate else { return }
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard let item = collectionView.item(at: indexPath) as? FileListThumbnailItem,
                  indexPath.item >= 0,
                  indexPath.item < displayRows.count else { continue }
            let row = displayRows[indexPath.item]
            item.setRowHoverHighlightEnabled(rowHoverHighlightEnabled)
            item.updateSelection(
                isRowSelected(row.id),
                highlightText: highlightText,
                row: row,
                isCut: isCutItem(row)
            )
            if item.representedRowID == row.id {
                item.refreshRowMetadata(row)
            }
        }
    }

    /// 剪切态变化时刷新可见缩略图半透明效果。
    public func refreshCutItemAppearance() {
        guard let collectionView else { return }
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard let item = collectionView.item(at: indexPath) as? FileListThumbnailItem,
                  indexPath.item >= 0,
                  indexPath.item < displayRows.count else { continue }
            let row = displayRows[indexPath.item]
            item.applyCutAppearance(isCut: isCutItem(row))
        }
    }
    
    // MARK: - Selection

    /// ⌘A / 编辑菜单「全选」：选中当前可见文件（跳过 `..`），并写回 SwiftUI selection。
    public func selectAllVisibleItems() {
        guard let collectionView else { return }
        var indexPaths = Set<IndexPath>()
        for (index, row) in displayRows.enumerated() where !row.isParentDirectoryEntry {
            indexPaths.insert(IndexPath(item: index, section: 0))
        }
        collectionView.selectionIndexPaths = indexPaths
        syncSelectionFromCollection(immediate: true)
        refreshVisibleItemAppearance()
    }
    
    private func syncSelectionIndexPathsOnly() {
        guard let collectionView, selectionGet != nil, selectionSet != nil else { return }
        let selected = resolvedBindingSelection()
        let collectionSelectedIDs = Set(
            collectionView.selectionIndexPaths.compactMap { indexPath -> String? in
                guard indexPath.item >= 0, indexPath.item < displayRows.count else { return nil }
                return displayRows[indexPath.item].id
            }
        )
        if let pending = pendingSwiftUISelectionIDs, pending == collectionSelectedIDs {
            return
        }
        if selected.isEmpty, !collectionSelectedIDs.isEmpty {
            scheduleSelectionSet(collectionSelectedIDs)
            return
        }
        
        var indexPaths = Set<IndexPath>()
        for (index, row) in displayRows.enumerated() where selected.contains(row.id) {
            indexPaths.insert(IndexPath(item: index, section: 0))
        }
        if collectionView.selectionIndexPaths != indexPaths {
            collectionView.selectionIndexPaths = indexPaths
        }
    }
    
    public func syncSelectionToCollection() {
        syncSelectionIndexPathsOnly()
        refreshVisibleItemAppearance()
    }
    
    func syncSelectionFromCollection(immediate: Bool = false) {
        guard let collectionView else { return }
        let ids = Set(
            collectionView.selectionIndexPaths.compactMap { indexPath -> String? in
                guard indexPath.item >= 0, indexPath.item < displayRows.count else { return nil }
                return displayRows[indexPath.item].id
            }
        )
        let current = resolvedBindingSelection()
        if current != ids {
            if immediate {
                applySelectionSetNow(ids)
            } else {
                scheduleSelectionSet(ids)
            }
        }
        recordRenameSelectionTimestamps()
        DispatchQueue.main.async { [weak self] in
            self?.refreshVisibleItemAppearance()
        }
    }
    
    override func applyQuickSearchMatchFocus(at row: Int) {
        guard let collectionView, row >= 0, row < displayRows.count else { return }
        let matchedRowID = displayRows[row].id
        let indexPath = IndexPath(item: row, section: 0)
        collectionView.scrollToItems(at: [indexPath], scrollPosition: .centeredVertically)
        selectionAnchorItem = row
        collectionView.selectionIndexPaths = [indexPath]
        syncSelectionFromCollection()
        interaction.onQuickSearchMatchSelected(matchedRowID)
    }
    
    func effectiveSelectionIDs() -> Set<String> {
        let collectionSelectedIDs = Set(
            (collectionView?.selectionIndexPaths ?? []).compactMap { indexPath -> String? in
                guard indexPath.item >= 0, indexPath.item < displayRows.count else { return nil }
                return displayRows[indexPath.item].id
            }
        )
        return FileListInteractionCoordinator.collectionEffectiveSelectionIDs(
            selectionGet: selectionGet,
            collectionSelectedIDs: collectionSelectedIDs
        )
    }
    
    // MARK: - Actions
    
    func openSelectedRow(openInDetachedPreview: Bool = false) {
        guard let collectionView,
              let indexPath = collectionView.selectionIndexPaths.sorted(by: { $0.item < $1.item }).first,
              indexPath.item >= 0,
              indexPath.item < displayRows.count else { return }
        onOpenRow?(FileListRowOpenIntent(
            row: displayRows[indexPath.item],
            openInDetachedPreview: openInDetachedPreview
        ))
    }

    func openRow(at indexPath: IndexPath, event: NSEvent? = nil) {
        guard indexPath.item >= 0, indexPath.item < displayRows.count else { return }
        let openInDetachedPreview = event?.modifierFlags.contains(.option) ?? false
        onOpenRow?(FileListRowOpenIntent(
            row: displayRows[indexPath.item],
            openInDetachedPreview: openInDetachedPreview
        ))
    }
    
    override func visibleDirectoryPaths() -> [String] {
        guard let collectionView else { return [] }
        let paths = collectionView.indexPathsForVisibleItems()
            .compactMap { indexPath -> String? in
                guard indexPath.item >= 0, indexPath.item < displayRows.count else { return nil }
                let row = displayRows[indexPath.item]
                guard row.isDirectory, !row.isParentDirectoryEntry else { return nil }
                guard !FileListApplicationBundle.isBundle(path: row.iconPath) else { return nil }
                return row.iconPath
            }
        return Array(Set(paths)).sorted()
    }

    override func hostWindowForDropHitTest() -> NSWindow? {
        collectionView?.window
    }
    
    func indexPath(for rowID: String) -> IndexPath? {
        guard let index = displayRows.firstIndex(where: { $0.id == rowID }) else { return nil }
        return IndexPath(item: index, section: 0)
    }
    
    func thumbnailItem(at indexPath: IndexPath) -> FileListThumbnailItem? {
        collectionView?.item(at: indexPath) as? FileListThumbnailItem
    }
    
    func gridColumnCount() -> Int {
        guard let collectionView else { return 1 }
        let inset = FileListThumbnailMetrics.contentInset
        let availableWidth = max(cellSize, collectionView.bounds.width - inset * 2)
        let stride = cellSize + FileListThumbnailMetrics.cellSpacing
        return max(1, Int(floor((availableWidth + FileListThumbnailMetrics.cellSpacing) / stride)))
    }
    
    // MARK: - Observers

    /// 进程级 ⌘-scroll monitor 回调；已处理返回 `true`（吞掉事件）。
    func handleCommandScrollWheelMonitorEvent(_ event: NSEvent) -> Bool {
        guard !isDismantled, let collectionView else { return false }
        guard event.window === collectionView.window else { return false }
        guard collectionView.window?.firstResponder === collectionView else { return false }
        guard event.modifierFlags.contains(.command) else { return false }

        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.5 else { return false }
        let direction: CGFloat = delta > 0 ? 1 : -1
        let next = FileListThumbnailMetrics.steppedCellSize(
            from: cellSize + direction * FileListThumbnailMetrics.cellSizeStep
        )
        guard next != cellSize else { return false }
        cellSize = next
        thumbnailGenerator.cancelInFlightRequests()
        applyGridLayout(to: collectionView, cellSize: next)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.onCellSizeChange?(next)
            self.pendingCollectionReloadFull = true
            self.scheduleCollectionReload()
        }
        return true
    }
    
    private func installObservers() {
        FileListLocalEventMonitors.registerThumbnailScrollWheel(self)
        
        if let scrollView {
            scrollBoundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.scheduleVisibleThumbnailLoad()
                self.scheduleVisibleDirectoryPathsNotify(debounce: 0.08)
            }
            scrollView.contentView.postsBoundsChangedNotifications = true
        }

        memoryPressureObserver = NotificationCenter.default.addObserver(
            forName: .meoFindMemoryPressure,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.thumbnailGenerator.clearMemoryCache()
            self?.thumbnailGenerator.trimDiskCache()
        }

        windowDidBecomeKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let window = notification.object as? NSWindow,
                  window === self.collectionView?.window else { return }
            self.flushSuspendedListingIfNeeded()
            self.scheduleVisibleThumbnailLoad(coalesce: false)
        }
    }
    
    func tearDownObservers() {
        if let memoryPressureObserver {
            NotificationCenter.default.removeObserver(memoryPressureObserver)
            self.memoryPressureObserver = nil
        }
        if let windowDidBecomeKeyObserver {
            NotificationCenter.default.removeObserver(windowDidBecomeKeyObserver)
            self.windowDidBecomeKeyObserver = nil
        }
        FileListLocalEventMonitors.unregisterThumbnailScrollWheel(self)
        if let scrollBoundsObserver {
            NotificationCenter.default.removeObserver(scrollBoundsObserver)
            self.scrollBoundsObserver = nil
        }
    }
}

// MARK: - NSCollectionViewDataSource

extension FileListThumbnailController: NSCollectionViewDataSource {
    public func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        displayRows.count
    }
    
    public func collectionView(
        _ collectionView: NSCollectionView,
        itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        let item = collectionView.makeItem(
            withIdentifier: FileListThumbnailItem.identifier,
            for: indexPath
        ) as! FileListThumbnailItem
        guard indexPath.item >= 0, indexPath.item < displayRows.count else { return item }
        prepareThumbnailItem(item, row: displayRows[indexPath.item])
        return item
    }
}

// MARK: - NSCollectionViewDelegate

extension FileListThumbnailController: NSCollectionViewDelegate {
    public func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        syncSelectionFromCollection()
    }
    
    public func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        syncSelectionFromCollection()
    }
}