import AppKit
import Foundation

// MARK: - Interaction state

extension FileListTableController {
    func commitRenameIfNeededForClick(pointInTable: NSPoint, in tableView: NSTableView) {
        guard isRenaming else { return }
        guard let frame = activeRenameFieldFrame(in: tableView), frame.contains(pointInTable) else {
            skipRenameArmOnCurrentMouseUp = true
            commitActiveRenameIfPossible()
            return
        }
    }

    func commitActiveRenameIfPossible() {
        guard isRenaming else { return }
        guard let field = activeRenameField() else {
            cancelRename()
            return
        }
        commitRename(newName: field.stringValue)
    }

    private func activeRenameField() -> FileListInlineRenameField? {
        guard let rowID = renamingRowID,
              let tableView,
              let row = displayRows.firstIndex(where: { $0.id == rowID }),
              let nameColumnIndex = tableView.tableColumns.firstIndex(where: {
                  FileListColumnID.from(column: $0) == .name
              }),
              let cell = tableView.view(atColumn: nameColumnIndex, row: row, makeIfNecessary: false) as? NSTableCellView,
              let field = renameField(in: cell),
              !field.isHidden
        else { return nil }
        return field
    }

    private func activeRenameFieldFrame(in tableView: NSTableView) -> NSRect? {
        guard let rowID = renamingRowID,
              let row = displayRows.firstIndex(where: { $0.id == rowID }),
              let nameColumnIndex = tableView.tableColumns.firstIndex(where: {
                  FileListColumnID.from(column: $0) == .name
              }),
              let cell = tableView.view(atColumn: nameColumnIndex, row: row, makeIfNecessary: false) as? NSTableCellView,
              let field = renameField(in: cell),
              !field.isHidden
        else { return nil }
        return field.convert(field.bounds, to: tableView)
    }

    // MARK: - Mouse & keyboard
    
    func handleTableFocusChanged(_ isFocused: Bool) {
        if !isFocused {
            clearRowHoverHighlight()
        } else {
            FileListFocusRegistry.claimActive(self)
            refreshRowHoverHighlightFromCurrentMouseLocation()
        }
        interaction.onTableFocusChanged(isFocused)
    }
    
    func willHandleMouseDown(_ event: NSEvent, row: Int, pointInTable: NSPoint) {
        FileListFocusRegistry.claimActive(self)
        mouseDownHandledByDisclosureToggle = false
        wasAlreadySelectedAtMouseDown = row >= 0 && row < displayRows.count && {
            guard let tableView else { return false }
            if tableView.selectedRowIndexes.contains(row) { return true }
            return effectiveSelectionIDs() == [displayRows[row].id]
        }()
        if let tableView, row >= 0, row < displayRows.count,
           isDisclosureTogglePoint(pointInTable, row: row, in: tableView) {
            interaction.onToggleExpand(displayRows[row])
            mouseDownHandledByDisclosureToggle = true
            mouseDownCanStartFileDrag = false
            mouseDownRow = row
            mouseDownLocation = nil
            mouseDownEvent = nil
            dragSessionActive = false
            pendingCollapseMultiSelectionOnMouseUp = false
            blankMouseDownEvent = nil
            blankDragSelecting = false
            pendingRenameRow = -1
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isModifierSelect = flags.contains(.command) || flags.contains(.shift)
        if isModifierSelect {
            // ⌘/⇧ 多选时禁止误触发文件拖或空白框选，避免刚改完的选中被覆盖。
            mouseDownCanStartFileDrag = false
        } else if let tableView, row >= 0, row < displayRows.count {
            // 多选且点在已选中行上：整行可拖（与 Finder 一致）；否则仅图标/文件名区可拖。
            let selection = effectiveSelectionIDs()
            let rowID = displayRows[row].id
            let canDragWholeSelectedRow =
                selection.count > 1
                && selection.contains(rowID)
                && tableView.selectedRowIndexes.contains(row)
            mouseDownCanStartFileDrag =
                canDragWholeSelectedRow
                || isFileDragStartPoint(pointInTable, row: row, in: tableView)
        } else {
            mouseDownCanStartFileDrag = false
        }
        mouseDownRow = row
        mouseDownLocation = event.locationInWindow
        mouseDownEvent = event
        dragSessionActive = false
        
        // 在行内非图标/文件名文字区按下时，拖动应进入框选而非文件拖拽。
        if !isModifierSelect, row >= 0, !mouseDownCanStartFileDrag {
            blankMouseDownEvent = event
            blankDragSelecting = false
        } else {
            blankMouseDownEvent = nil
            blankDragSelecting = false
        }
    }

    func shouldUseDefaultMouseDown(for row: Int, event: NSEvent) -> Bool {
        if mouseDownHandledByDisclosureToggle { return false }
        guard row >= 0, row < displayRows.count else { return true }
        // 双击第二下时行往往已选中；须走系统 mouseDown 才能触发 doubleAction。
        if event.clickCount >= 2 { return true }
        // 普通单击与 ⌘/⇧ 均自行处理：自定义 selectRowIndexes 不会更新 NSTableView
        // 内部 Shift 锚点，依赖 super.mouseDown 会导致 ⇧ 范围选失效。
        return false
    }
    
    func handleRowMouseDown(row: Int, event: NSEvent) {
        if mouseDownHandledByDisclosureToggle { return }
        guard let tableView, row >= 0, row < displayRows.count else { return }
        guard event.clickCount == 1 else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if flags.contains(.shift) {
            pendingCollapseMultiSelectionOnMouseUp = false
            applyShiftClickSelection(at: row, in: tableView)
            pendingRenameRow = -1
            refreshVisibleRowContentClip()
            return
        }

        if flags.contains(.command) {
            pendingCollapseMultiSelectionOnMouseUp = false
            toggleCommandClickSelection(at: row, in: tableView)
            pendingRenameRow = -1
            refreshVisibleRowContentClip()
            return
        }

        selectionAnchorRow = row
        let selected = tableView.selectedRowIndexes
        if !selected.contains(row) {
            // selectRowIndexes → selectionDidChange 已 scheduleSelectionSet；勿同步再写 SwiftUI。
            pendingCollapseMultiSelectionOnMouseUp = false
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            pendingRenameRow = -1
        } else if selected.count > 1 {
            // 按下时保持多选以便拖拽整组；松开且未拖时再收成单项。
            pendingCollapseMultiSelectionOnMouseUp = true
            pendingRenameRow = -1
        } else if shouldBeginRenameOnMouseUp(row: row, pointInTable: tableView.convert(event.locationInWindow, from: nil)) {
            pendingCollapseMultiSelectionOnMouseUp = false
            pendingRenameRow = row
        } else {
            pendingCollapseMultiSelectionOnMouseUp = false
            pendingRenameRow = -1
        }
        refreshVisibleRowContentClip()
    }

    private func applyShiftClickSelection(at row: Int, in tableView: NSTableView) {
        let anchor = selectionAnchorRow
            ?? tableView.selectedRowIndexes.sorted().first
            ?? row
        let indexes = FileListInteractionCoordinator.rowIndexesInShiftRange(
            anchorRow: anchor,
            targetRow: row,
            rowCount: displayRows.count
        )
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
    }

    private func toggleCommandClickSelection(at row: Int, in tableView: NSTableView) {
        let indexes = FileListInteractionCoordinator.rowIndexesAfterCommandToggle(
            current: tableView.selectedRowIndexes,
            row: row,
            rowCount: displayRows.count
        )
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
    }
    
    func didHandleMouseDown(_ event: NSEvent, row: Int) {
        if mouseDownHandledByDisclosureToggle { return }
        _ = row
        mouseDownEvent = event
        mouseDownDragSelectionIDs = effectiveSelectionIDs()
    }
    
    func handleBlankMouseDown(_ event: NSEvent) {
        // 空白区按下时丢弃行上的按压状态，避免误触发文件拖拽。
        mouseDownEvent = nil
        mouseDownLocation = nil
        mouseDownRow = -1
        mouseDownDragSelectionIDs = []
        dragSessionActive = false
        pendingCollapseMultiSelectionOnMouseUp = false
        
        blankMouseDownEvent = event
        blankDragSelecting = false
        
        if event.clickCount >= 2 {
            blankMouseDownEvent = nil
            interaction.onBlankDoubleClick()
            return
        }
        clearSelectionOnBlankClickIfNeeded()
        interaction.onBlankSingleClick()
    }
    
    /// 空白区单击：取消表格与 binding 中的选中高亮（右侧 padding 列、列表下方留白）。
    private func clearSelectionOnBlankClickIfNeeded() {
        guard let tableView else { return }
        let hasTableSelection = !tableView.selectedRowIndexes.isEmpty
        let hasBindingSelection = !(selectionGet?().isEmpty ?? true)
        guard hasTableSelection || hasBindingSelection else { return }
        
        if hasTableSelection {
            tableView.deselectAll(nil)
        } else if hasBindingSelection {
            scheduleSelectionSet([])
        }
        selectionAnchorRow = nil
        refreshVisibleRowContentClip()
    }
    
    /// 空白区纵向框选；不触发文件拖放。
    func handleBlankMouseDragged(_ event: NSEvent) -> Bool {
        guard let startEvent = blankMouseDownEvent, let tableView else { return false }
        
        if !blankDragSelecting {
            let deltaX = event.locationInWindow.x - startEvent.locationInWindow.x
            let deltaY = event.locationInWindow.y - startEvent.locationInWindow.y
            guard hypot(deltaX, deltaY) >= dragThreshold else { return true }
            blankDragSelecting = true
            cancelPendingMultiSelectionCollapse()
            FileListContentInteractionNotifier.notifyDidBegin()
        }
        
        let startY = tableView.convert(startEvent.locationInWindow, from: nil).y
        let currentY = tableView.convert(event.locationInWindow, from: nil).y
        let rows = FileListInteractionCoordinator.rowsInVerticalRange(
            minY: startY,
            maxY: currentY,
            in: tableView
        )
        tableView.selectRowIndexes(rows, byExtendingSelection: false)
        selectionAnchorRow = rows.sorted().first
        syncSelectionFromTable()
        refreshVisibleRowContentClip()
        return true
    }
    
    func handleBlankMouseUp() {
        if blankDragSelecting || dragSessionActive {
            FileListContentInteractionNotifier.notifyDidEnd()
        }
        blankMouseDownEvent = nil
        blankDragSelecting = false
        mouseDownCanStartFileDrag = false
    }

    private func showBlankContextMenu(for event: NSEvent) {
        guard let tableView else { return }
        FileListInteractionCoordinator.showBlankContextMenu(
            for: event,
            on: tableView,
            actions: interaction.blankMenuActions
        )
    }

    func handleMouseDragged(_ event: NSEvent) -> Bool {
        if isRenaming { return false }
        if pendingRenameRow >= 0 {
            pendingRenameRow = -1
        }
        if handleBlankMouseDragged(event) { return true }

        guard !dragSessionActive,
              let start = mouseDownLocation,
              mouseDownEvent != nil,
              mouseDownCanStartFileDrag else { return false }

        let distance = hypot(
            event.locationInWindow.x - start.x,
            event.locationInWindow.y - start.y
        )
        guard distance >= dragThreshold else { return false }
        let row = mouseDownRow
        guard row >= 0, row < displayRows.count else { return false }
        guard let startEvent = mouseDownEvent else { return false }

        if let tableView, !tableView.selectedRowIndexes.contains(row) {
            let flags = mouseDownEvent?.modifierFlags ?? []
            if !flags.contains(.command) && !flags.contains(.shift) {
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                syncSelectionFromTable()
                refreshVisibleRowContentClip()
            }
        }

        let started = beginDrag(
            for: displayRows[row],
            rowIndex: row,
            startEvent: startEvent,
            dragEvent: event
        )
        dragSessionActive = started
        if started {
            cancelPendingMultiSelectionCollapse()
        }
        return started
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        if isRenaming {
            if event.keyCode == 36 || event.keyCode == 76 {
                commitActiveRenameIfPossible()
                return true
            }
            if event.keyCode == 53 {
                cancelRename()
                return true
            }
            return false
        }

        if event.keyCode == 36 || event.keyCode == 76, let tableView {
            let row = tableView.selectedRow
            guard row >= 0, row < displayRows.count else { return false }
            let flags = event.modifierFlags
            if flags.contains(.command), !flags.contains(.control), !flags.contains(.option) {
                onOpenRow?(FileListRowOpenIntent(row: displayRows[row], openInDetachedPreview: true))
                return true
            }
            guard !flags.contains(.command),
                  !flags.contains(.control),
                  !flags.contains(.option) else { return false }
            onOpenRow?(FileListRowOpenIntent(row: displayRows[row]))
            return true
        }
        
        let flags = event.modifierFlags
        if !flags.contains(.command), !flags.contains(.control), !flags.contains(.option) {
            if FileListInteractionCoordinator.handleQuickSearchKeys(
                event: event,
                interaction: interaction,
                effectiveSelectionIDs: { [weak self] in self?.effectiveSelectionIDs() ?? [] }
            ) {
                return true
            }
        }

        return FileListInteractionCoordinator.handleDeleteKey(event: event, interaction: interaction)
    }

    func handleKeyUp(_ event: NSEvent) -> Bool {
        if isRenaming { return false }
        return FileListInteractionCoordinator.handleQuickSearchKeyUp(event: event, interaction: interaction)
    }

    func handleRightMouseDown(_ event: NSEvent) {
        guard let tableView else { return }
        let point = tableView.convert(event.locationInWindow, from: nil)
        
        if isRenaming,
           let rowID = renamingRowID,
           let row = displayRows.firstIndex(where: { $0.id == rowID }),
           let nameColumnIndex = tableView.tableColumns.firstIndex(where: {
               FileListColumnID.from(column: $0) == .name
           }),
           let cell = tableView.view(atColumn: nameColumnIndex, row: row, makeIfNecessary: false) as? NSTableCellView,
           let field = renameField(in: cell),
           !field.isHidden {
            let pointInField = field.convert(point, from: tableView)
            if field.bounds.contains(pointInField) {
                tableView.window?.makeFirstResponder(field)
                field.rightMouseDown(with: event)
                return
            }
        }
        
        if isBlankInteractivePoint(point, in: tableView) {
            showBlankContextMenu(for: event)
            return
        }
        
        let row = tableView.row(at: point)
        
        if row >= 0, row < displayRows.count {
            if !tableView.selectedRowIndexes.contains(row) {
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                selectionAnchorRow = row
                syncSelectionFromTable()
            }
            let clickedRow = displayRows[row]
            let selectedIDs = selectedRowIDs(from: tableView)
            if let menu = interaction.makeContextMenu(clickedRow, selectedIDs) {
                let fileURLs = FileListServiceURLs.from(rows: displayRows, selectedIDs: selectedIDs)
                interaction.popUpContextMenu(menu, event, tableView, fileURLs)
            }
            return
        }
        
        guard tableView.bounds.contains(point), interaction.blankMenuActions.isEnabled else { return }
        showBlankContextMenu(for: event)
    }
    
    // MARK: - Helpers
    
    func effectiveSelectionIDs() -> Set<String> {
        guard let tableView else {
            var ids = selectionGet?() ?? []
            ids.remove(FileListRow.parentDirectoryID)
            return ids
        }
        let tableSelectedIDs = Set(
            tableView.selectedRowIndexes.compactMap { row -> String? in
                guard row >= 0, row < displayRows.count else { return nil }
                let item = displayRows[row]
                guard !item.isParentDirectoryEntry else { return nil }
                return item.id
            }
        )
        return FileListInteractionCoordinator.tableEffectiveSelectionIDs(
            selectionGet: selectionGet,
            tableSelectedRowIDs: tableSelectedIDs
        )
    }
    
    private func selectedRowIDs(from tableView: NSTableView) -> Set<String> {
        Set(
            tableView.selectedRowIndexes.compactMap { row -> String? in
                guard row >= 0, row < displayRows.count else { return nil }
                return displayRows[row].id
            }
        )
    }
}
