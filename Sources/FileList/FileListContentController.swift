import AppKit
import Foundation
import UniformTypeIdentifiers

/// 列表模式与缩略图模式共享的行状态、搜索追踪、重命名与指针会话状态。
public class FileListContentController: NSObject {
    var sourceRows: [FileListRow] = []
    var displayRows: [FileListRow] = []
    var selectionGet: (() -> Set<String>)?
    var selectionSet: ((Set<String>) -> Void)?
    /// AppKit 已改选中、尚未写回 SwiftUI 的集合。避免 updateNSView 用旧 binding 把高亮打回。
    var pendingSwiftUISelectionIDs: Set<String>?
    private var pendingSelectionSyncWorkItem: DispatchWorkItem?
    weak var preferencesStore: FileListPreferencesStore?
    var interaction = FileListTableInteraction()

    var lastSearchText = ""
    var lastQuickSearchText = ""
    var lastListingSignatureHash = 0
    var lastListingContentHash = 0
    var lastAppliedSort: FileListSortState?
    /// 用于区分「换目录」与「同目录列举刷新」（改名/增删）：仅换目录时滚到顶部。
    var lastDirectoryPath: String?

    let renameCoordinator = FileListRenameCoordinator()
    let dragThreshold = FileListInteractionCoordinator.dragThreshold

    var mouseDownLocation: NSPoint?
    var mouseDownEvent: NSEvent?
    var mouseDownCanStartFileDrag = false
    /// mouseDown 处理完成后的选中快照，供拖拽使用，避免拖起前选中被收成单项。
    var mouseDownDragSelectionIDs: Set<String> = []
    var dragSessionActive = false
    /// 普通单击点在多选已选项上时置位；mouseUp 且未拖拽则收成单项。
    var pendingCollapseMultiSelectionOnMouseUp = false
    var blankMouseDownEvent: NSEvent?
    var blankDragSelecting = false
    var wasAlreadySelectedAtMouseDown = false

    var directorySizeDisplay: ((String) -> DirectorySizeDisplayInfo)?
    var lastDirectorySizeRevision: UInt = 0
    var pendingDirectorySizeRefresh = false

    var directoryItemCountDisplay: ((String) -> DirectoryItemCountDisplayInfo)?
    var lastDirectoryItemCountRevision: UInt = 0
    var pendingDirectoryItemCountRefresh = false

    public var onOpenRow: ((FileListRowOpenIntent) -> Void)?
    public var onVisibleDirectoryPathsChanged: (([String]) -> Void)?
    /// 悬停行变更（含 `nil` 清除）；`anchor` 用于浮动预览定位。
    public var onHoverRowChange: ((FileListRow?, NSView?) -> Void)?
    var lastHoverReportedRowID: String?

    func notifyHoverRowChange(item: FileListRow?, anchor: NSView?) {
        guard onHoverRowChange != nil else { return }
        let nextID = item?.id
        guard nextID != lastHoverReportedRowID else { return }
        lastHoverReportedRowID = nextID
        onHoverRowChange?(item, anchor)
    }

    var visiblePathsNotifyWorkItem: DispatchWorkItem?
    var lastReportedVisibleDirectoryPaths: [String] = []

    var renamingRowID: String? {
        get { renameCoordinator.renamingRowID }
        set { renameCoordinator.renamingRowID = newValue }
    }

    var isRenaming: Bool { renameCoordinator.isRenaming }

    var isUserPointerActive: Bool {
        dragSessionActive
            || blankDragSelecting
            || mouseDownEvent != nil
            || blankMouseDownEvent != nil
    }

    // MARK: - Update pipeline (shared)

    struct ListingUpdatePlan {
        let searchChanged: Bool
        let quickSearchChanged: Bool
        let listingChanged: Bool
        let mergedSourceRows: [FileListRow]
        let sortedDisplayRows: [FileListRow]
        let orderChanged: Bool
        let displayUnchanged: Bool
    }

    func bindUpdateContext(
        interaction: FileListTableInteraction,
        selectionGet: @escaping () -> Set<String>,
        selectionSet: @escaping (Set<String>) -> Void,
        preferencesStore: FileListPreferencesStore
    ) {
        self.interaction = interaction
        self.selectionGet = selectionGet
        self.selectionSet = selectionSet
        self.preferencesStore = preferencesStore
    }

    /// listing / 搜索 / 排序未变时可供 Host 走轻量路径（只重绑 selection / interaction）。
    func isListingFingerprintUnchanged(
        rows: [FileListRow],
        interaction: FileListTableInteraction,
        sort: FileListSortState
    ) -> Bool {
        FileListListingSignature.hash(for: rows) == lastListingSignatureHash
            && FileListListingSignature.contentHash(for: rows) == lastListingContentHash
            && interaction.searchText == lastSearchText
            && interaction.quickSearchText == lastQuickSearchText
            && lastAppliedSort == sort
            && !sourceRows.isEmpty
    }

    /// 宿主 dismantle / 关标签时断开对 SwiftUI 闭包的强引用，避免控制器滞留。
    func clearHostBindings() {
        pendingSelectionSyncWorkItem?.cancel()
        pendingSelectionSyncWorkItem = nil
        pendingSwiftUISelectionIDs = nil
        selectionGet = nil
        selectionSet = nil
        onOpenRow = nil
        onVisibleDirectoryPathsChanged = nil
        onHoverRowChange = nil
        lastHoverReportedRowID = nil
        interaction = FileListTableInteraction()
        preferencesStore = nil
        directorySizeDisplay = nil
        directoryItemCountDisplay = nil
    }

    /// 供 sync-to-view 使用：优先 pending，避免延后写 binding 期间把 AppKit 高亮冲掉。
    func resolvedBindingSelection() -> Set<String> {
        pendingSwiftUISelectionIDs ?? selectionGet?() ?? []
    }

    /// 先让 AppKit 完成本次事件的选中绘制，再异步写 SwiftUI（多标签时 ContentView 整树重建很贵）。
    func scheduleSelectionSet(_ ids: Set<String>) {
        pendingSwiftUISelectionIDs = ids
        pendingSelectionSyncWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSelectionSyncWorkItem = nil
            guard let selectionSet = self.selectionSet else {
                self.pendingSwiftUISelectionIDs = nil
                return
            }
            let current = self.selectionGet?() ?? []
            if current != ids {
                selectionSet(ids)
            }
            if self.pendingSwiftUISelectionIDs == ids {
                self.pendingSwiftUISelectionIDs = nil
            }
        }
        pendingSelectionSyncWorkItem = work
        DispatchQueue.main.async(execute: work)
    }

    func applySelectionSetNow(_ ids: Set<String>) {
        pendingSelectionSyncWorkItem?.cancel()
        pendingSelectionSyncWorkItem = nil
        pendingSwiftUISelectionIDs = nil
        guard let selectionSet else { return }
        if selectionGet?() != ids {
            selectionSet(ids)
        }
    }

    /// 当前列举相对上次是否换了目录（路径变化才应滚到列表顶部）。
    func noteDirectoryPathForListingUpdate() -> Bool {
        let path = interaction.currentDirectoryDropPath
        let changed = path != lastDirectoryPath
        if let path {
            lastDirectoryPath = path
        }
        return changed
    }

    func prepareListingUpdate(
        rows: [FileListRow],
        metadataProviders: FileListDirectoryMetadataRefresh.Providers
    ) -> ListingUpdatePlan {
        let searchChanged = interaction.searchText != lastSearchText
        lastSearchText = interaction.searchText
        let quickSearchChanged = interaction.quickSearchText != lastQuickSearchText
        lastQuickSearchText = interaction.quickSearchText

        let listingHash = FileListListingSignature.hash(for: rows)
        let contentHash = FileListListingSignature.contentHash(for: rows)
        let listingChanged = listingHash != lastListingSignatureHash
        if listingChanged {
            lastListingSignatureHash = listingHash
            lastDirectorySizeRevision = 0
            lastDirectoryItemCountRevision = 0
        }
        if contentHash != lastListingContentHash {
            lastListingContentHash = contentHash
        }

        let previousSourceRows = sourceRows
        // 列举变更（删除兄弟项 / 刷新 / 进出目录）时也合并元数据：保留仍存在行的已算大小，
        // 并优先用 provider / 粘性 overlay 回填；同时保留注释/标签，避免关窗全量 update 冲掉。
        let mergedRows = FileListDirectoryMetadataRefresh.mergePreservingMetadata(
            incoming: rows,
            existing: previousSourceRows,
            providers: metadataProviders
        )
        sourceRows = mergedRows
        // content hash 以合并后为准，避免随后又被当成「内容变了」用空注释再刷一遍。
        lastListingContentHash = FileListListingSignature.contentHash(for: mergedRows)

        let sort = preferencesStore?.sort ?? FileListSortState.default
        lastAppliedSort = sort
        let previousDisplayRows = displayRows
        let newDisplay = FileListSortEngine.sorted(mergedRows, by: sort)
        let orderChanged = newDisplay.map(\.id) != previousDisplayRows.map(\.id)
        let displayUnchanged = !orderChanged
            && !searchChanged
            && !quickSearchChanged
            && !listingChanged
            && newDisplay == previousDisplayRows

        displayRows = newDisplay
        if orderChanged {
            lastReportedVisibleDirectoryPaths = []
        }

        return ListingUpdatePlan(
            searchChanged: searchChanged,
            quickSearchChanged: quickSearchChanged,
            listingChanged: listingChanged,
            mergedSourceRows: mergedRows,
            sortedDisplayRows: newDisplay,
            orderChanged: orderChanged,
            displayUnchanged: displayUnchanged
        )
    }

    func setDisplayRows(_ rows: [FileListRow]) {
        displayRows = rows
    }

    // MARK: - Quick search

    func quickSearchKeyword() -> String? {
        let keyword = interaction.quickSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return nil }
        return keyword
    }

    func rowMatchesQuickSearch(_ row: FileListRow, keyword: String) -> Bool {
        !row.isParentDirectoryEntry
            && row.name.range(
                of: keyword,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: nil,
                locale: .current
            ) != nil
    }

    func quickSearchMatchIndices() -> [Int] {
        guard let keyword = quickSearchKeyword() else { return [] }
        return displayRows.indices.filter { rowMatchesQuickSearch(displayRows[$0], keyword: keyword) }
    }

    func firstQuickSearchMatchIndex() -> Int? {
        quickSearchMatchIndices().first
    }

    func currentSelectedDisplayRowIndex() -> Int? {
        guard let selectionGet else { return nil }
        let selected = selectionGet()
        for id in selected {
            if let index = displayRows.firstIndex(where: { $0.id == id }) {
                return index
            }
        }
        return nil
    }

    public func cycleQuickSearchMatch(forward: Bool) {
        let matches = quickSearchMatchIndices()
        guard matches.count > 1 else { return }
        let current = currentSelectedDisplayRowIndex()
        guard let row = FileListInteractionCoordinator.nextQuickSearchMatchIndex(
            in: matches,
            from: current,
            forward: forward
        ) else { return }
        applyQuickSearchMatchFocus(at: row)
    }

    func scrollToFirstQuickSearchMatchIfNeeded() {
        guard let row = firstQuickSearchMatchIndex() else { return }
        applyQuickSearchMatchFocus(at: row)
    }

    func applyQuickSearchMatchFocus(at row: Int) {
        _ = row
    }

    // MARK: - Visible directory paths

    func scheduleVisibleDirectoryPathsNotify(debounce: TimeInterval = 0.12) {
        visiblePathsNotifyWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reportVisibleDirectoryPathsIfNeeded()
        }
        visiblePathsNotifyWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    func reportVisibleDirectoryPathsIfNeeded() {
        guard onVisibleDirectoryPathsChanged != nil else { return }
        let paths = visibleDirectoryPaths()
        guard paths != lastReportedVisibleDirectoryPaths else { return }
        lastReportedVisibleDirectoryPaths = paths
        onVisibleDirectoryPathsChanged?(paths)
    }

    func visibleDirectoryPaths() -> [String] {
        []
    }

    func isDropInsideHostWindow(screenPoint: NSPoint) -> Bool {
        FileListDragDropSupport.isScreenPointInsideWindow(screenPoint, window: hostWindowForDropHitTest())
    }

    func hostWindowForDropHitTest() -> NSWindow? {
        nil
    }

    // MARK: - Pointer session cleanup (subclass extends)

    func clearBlankDragState() {
        if blankDragSelecting || dragSessionActive {
            FileListContentInteractionNotifier.notifyDidEnd()
        }
        blankMouseDownEvent = nil
        blankDragSelecting = false
        mouseDownCanStartFileDrag = false
        mouseDownDragSelectionIDs = []
        pendingCollapseMultiSelectionOnMouseUp = false
    }

    func noteDragSessionEnded(performingDrop: Bool) {
        dragSessionActive = false
        pendingCollapseMultiSelectionOnMouseUp = false
        FileListContentInteractionNotifier.notifyDidEnd()
        mouseDownLocation = nil
        mouseDownEvent = nil
        mouseDownCanStartFileDrag = false
        mouseDownDragSelectionIDs = []
        if performingDrop {
            DispatchQueue.main.async { [weak self] in
                self?.interaction.onDragEnded()
            }
        }
    }

    func cancelPendingMultiSelectionCollapse() {
        pendingCollapseMultiSelectionOnMouseUp = false
    }

}

enum FileListDragDropRegistration {
    static let fileURLPasteboardTypes: [NSPasteboard.PasteboardType] = FileListExternalFileDrag.pasteboardTypes

    static func registerDragTypes(on view: NSView) {
        view.registerForDraggedTypes(fileURLPasteboardTypes)
    }

    static func configureSourceMasks(on view: NSView) {
        if let collectionView = view as? NSCollectionView {
            collectionView.setDraggingSourceOperationMask(.move, forLocal: true)
            collectionView.setDraggingSourceOperationMask(.every, forLocal: false)
        } else if let tableView = view as? NSTableView {
            tableView.setDraggingSourceOperationMask(.move, forLocal: true)
            tableView.setDraggingSourceOperationMask(.every, forLocal: false)
        }
    }
}
