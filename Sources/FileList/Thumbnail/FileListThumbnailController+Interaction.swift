import AppKit
import Foundation

extension FileListThumbnailController {
    func handleCollectionFocusChanged(_ isFocused: Bool) {
        if isFocused {
            FileListFocusRegistry.claimActive(self)
        }
        interaction.onTableFocusChanged(isFocused)
    }
    
    func willHandleItemMouseDown(_ event: NSEvent, indexPath: IndexPath) {
        FileListFocusRegistry.claimActive(self)
        if isRenaming {
            commitActiveRenameIfPossible()
        }
        wasAlreadySelectedAtMouseDown = collectionView?.selectionIndexPaths.contains(indexPath) == true
            || {
                guard indexPath.item >= 0, indexPath.item < displayRows.count else { return false }
                return effectiveSelectionIDs() == [displayRows[indexPath.item].id]
            }()
        
        mouseDownIndexPath = indexPath
        mouseDownLocation = event.locationInWindow
        mouseDownEvent = event
        mouseDownCanStartFileDrag = true
        blankMouseDownEvent = nil
        blankDragSelecting = false
        dragSessionActive = false
        pendingRenameIndexPath = nil
    }
    
    func handleItemClickMouseDown(indexPath: IndexPath, event: NSEvent) {
        guard let collectionView, indexPath.item >= 0, indexPath.item < displayRows.count else { return }
        guard event.clickCount == 1 else { return }
        let flags = event.modifierFlags
        let item = indexPath.item

        if flags.contains(.shift) {
            pendingCollapseMultiSelectionOnMouseUp = false
            applyShiftClickSelection(at: item, in: collectionView)
            return
        }

        if flags.contains(.command) {
            pendingCollapseMultiSelectionOnMouseUp = false
            toggleCommandClickSelection(at: indexPath, in: collectionView)
            return
        }

        selectionAnchorItem = item
        let selected = collectionView.selectionIndexPaths
        if !selected.contains(indexPath) {
            // 赋值会走 didSelect/didDeselect → syncSelectionFromCollection（已异步）。
            pendingCollapseMultiSelectionOnMouseUp = false
            collectionView.selectionIndexPaths = [indexPath]
            syncSelectionFromCollection(immediate: false)
        } else if selected.count > 1 {
            // 按下时保持多选以便拖拽整组；松开且未拖时再收成单项。
            pendingCollapseMultiSelectionOnMouseUp = true
            pendingRenameIndexPath = nil
        } else if shouldBeginRenameOnMouseUp(indexPath: indexPath, pointInCollection: collectionView.convert(event.locationInWindow, from: nil)) {
            pendingCollapseMultiSelectionOnMouseUp = false
            pendingRenameIndexPath = indexPath
        } else {
            pendingCollapseMultiSelectionOnMouseUp = false
        }
    }

    private func applyShiftClickSelection(at item: Int, in collectionView: NSCollectionView) {
        let anchor = selectionAnchorItem
            ?? collectionView.selectionIndexPaths.sorted(by: { $0.item < $1.item }).first?.item
            ?? item
        let indexPaths = FileListThumbnailCollectionLayoutSupport.indexPathsInGridRect(
            anchorItem: anchor,
            targetItem: item,
            columnCount: gridColumnCount(),
            itemCount: displayRows.count
        )
        collectionView.selectionIndexPaths = indexPaths
        syncSelectionFromCollection(immediate: false)
    }

    private func toggleCommandClickSelection(at indexPath: IndexPath, in collectionView: NSCollectionView) {
        var selection = collectionView.selectionIndexPaths
        if selection.contains(indexPath) {
            selection.remove(indexPath)
        } else {
            selection.insert(indexPath)
        }
        collectionView.selectionIndexPaths = selection
        syncSelectionFromCollection(immediate: false)
    }
    
    func didHandleItemMouseDown(_ event: NSEvent) {
        mouseDownEvent = event
        mouseDownDragSelectionIDs = effectiveSelectionIDs()
    }
    
    func handleBlankMouseDown(_ event: NSEvent) {
        if isRenaming {
            commitActiveRenameIfPossible()
        }
        mouseDownIndexPath = nil
        mouseDownLocation = nil
        mouseDownEvent = nil
        mouseDownCanStartFileDrag = false
        mouseDownDragSelectionIDs = []
        dragSessionActive = false
        pendingCollapseMultiSelectionOnMouseUp = false
        pendingRenameIndexPath = nil
        
        guard event.clickCount == 1 else {
            if event.clickCount >= 2 {
                interaction.onBlankDoubleClick()
            }
            return
        }
        
        blankMouseDownEvent = event
        blankDragSelecting = false
        collectionView?.window?.makeFirstResponder(collectionView)
        clearSelectionOnBlankClickIfNeeded()
        interaction.onBlankSingleClick()
    }
    
    func handleBlankMouseUp() {
        clearBlankDragState()
        mouseDownCanStartFileDrag = false
    }
    
    func finishPointerInteractionIfNeeded() {
        if let pending = pendingRenameIndexPath {
            pendingRenameIndexPath = nil
            beginRename(indexPath: pending)
        }
        collapseMultiSelectionToClickedItemIfNeeded()
        mouseDownEvent = nil
        mouseDownIndexPath = nil
        mouseDownLocation = nil
        mouseDownCanStartFileDrag = false
        mouseDownDragSelectionIDs = []
        pendingCollapseMultiSelectionOnMouseUp = false
        flushPendingDirectorySizeRefreshIfNeeded()
        flushPendingDirectoryItemCountRefreshIfNeeded()
    }

    /// 多选时普通单击已选项：松开且未拖拽则只保留点击项（与 Finder 一致）。
    private func collapseMultiSelectionToClickedItemIfNeeded() {
        guard pendingCollapseMultiSelectionOnMouseUp else { return }
        pendingCollapseMultiSelectionOnMouseUp = false
        guard let collectionView, let indexPath = mouseDownIndexPath else { return }
        let flags = mouseDownEvent?.modifierFlags ?? []
        guard FileListInteractionCoordinator.shouldCollapseMultiSelectionOnMouseUp(
            selectedCount: collectionView.selectionIndexPaths.count,
            clickedIsSelected: collectionView.selectionIndexPaths.contains(indexPath),
            didDragDuringPointerSession: dragSessionActive,
            modifierFlags: flags
        ) else { return }

        selectionAnchorItem = indexPath.item
        collectionView.selectionIndexPaths = [indexPath]
        syncSelectionFromCollection(immediate: false)
        refreshVisibleItemAppearance()
    }
    
    private func clearSelectionOnBlankClickIfNeeded() {
        guard let collectionView else { return }
        let hasSelection = !collectionView.selectionIndexPaths.isEmpty
            || !(selectionGet?().isEmpty ?? true)
        guard hasSelection else { return }
        
        collectionView.selectionIndexPaths = []
        selectionAnchorItem = nil
        scheduleSelectionSet([])
        refreshVisibleItemAppearance()
    }
    
    func handleMouseDragged(_ event: NSEvent) -> Bool {
        if isRenaming { return false }
        
        if let start = mouseDownLocation {
            let distance = hypot(
                event.locationInWindow.x - start.x,
                event.locationInWindow.y - start.y
            )
            if distance >= dragThreshold, pendingRenameIndexPath != nil {
                pendingRenameIndexPath = nil
            }
        }
        
        if handleBlankRubberBandDrag(event) { return true }
        
        let itemDragPending = !dragSessionActive
            && mouseDownIndexPath != nil
            && mouseDownCanStartFileDrag
            && mouseDownEvent != nil
            && mouseDownLocation != nil
        
        guard itemDragPending,
              let start = mouseDownLocation,
              let indexPath = mouseDownIndexPath else { return dragSessionActive }
        
        let distance = hypot(
            event.locationInWindow.x - start.x,
            event.locationInWindow.y - start.y
        )
        guard distance >= dragThreshold else { return true }
        guard indexPath.item >= 0, indexPath.item < displayRows.count else { return true }
        guard let startEvent = mouseDownEvent else { return true }

        if let collectionView, !collectionView.selectionIndexPaths.contains(indexPath) {
            let flags = mouseDownEvent?.modifierFlags ?? []
            if !flags.contains(.command), !flags.contains(.shift) {
                collectionView.selectionIndexPaths = [indexPath]
                syncSelectionFromCollection()
            }
        }
        
        let started = beginDrag(
            for: displayRows[indexPath.item],
            indexPath: indexPath,
            startEvent: startEvent,
            dragEvent: event
        )
        dragSessionActive = started
        if started {
            cancelPendingMultiSelectionCollapse()
        }
        return started
    }
    
    private func handleBlankRubberBandDrag(_ event: NSEvent) -> Bool {
        guard let startEvent = blankMouseDownEvent, let collectionView else { return false }
        
        if !blankDragSelecting {
            let deltaX = event.locationInWindow.x - startEvent.locationInWindow.x
            let deltaY = event.locationInWindow.y - startEvent.locationInWindow.y
            guard hypot(deltaX, deltaY) >= dragThreshold else { return true }
            blankDragSelecting = true
            cancelPendingMultiSelectionCollapse()
            FileListContentInteractionNotifier.notifyDidBegin()
        }
        
        let startPoint = collectionView.convert(startEvent.locationInWindow, from: nil)
        let currentPoint = collectionView.convert(event.locationInWindow, from: nil)
        let selectionRect = NSRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(currentPoint.x - startPoint.x),
            height: abs(currentPoint.y - startPoint.y)
        )
        
        let indexPaths = FileListThumbnailCollectionLayoutSupport.indexPaths(
            intersecting: selectionRect,
            in: collectionView
        )
        collectionView.selectionIndexPaths = indexPaths
        syncSelectionFromCollection()
        return true
    }
    
    func handleRightMouseDown(_ event: NSEvent) {
        guard let collectionView else { return }
        let point = collectionView.convert(event.locationInWindow, from: nil)
        
        if let indexPath = collectionView.indexPath(at: point),
           indexPath.item >= 0,
           indexPath.item < displayRows.count {
            if !collectionView.selectionIndexPaths.contains(indexPath) {
                collectionView.selectionIndexPaths = [indexPath]
                selectionAnchorItem = indexPath.item
                syncSelectionFromCollection()
            }
            let clickedRow = displayRows[indexPath.item]
            let selectedIDs = selectedIDs(from: collectionView)
            if let menu = interaction.makeContextMenu(clickedRow, selectedIDs) {
                let fileURLs = FileListServiceURLs.from(rows: displayRows, selectedIDs: selectedIDs)
                interaction.popUpContextMenu(menu, event, collectionView, fileURLs)
            }
            return
        }
        
        guard collectionView.bounds.contains(point), interaction.blankMenuActions.isEnabled else { return }
        showBlankContextMenu(for: event)
    }
    
    private func selectedIDs(from collectionView: NSCollectionView) -> Set<String> {
        Set(
            collectionView.selectionIndexPaths.compactMap { indexPath -> String? in
                guard indexPath.item >= 0, indexPath.item < displayRows.count else { return nil }
                return displayRows[indexPath.item].id
            }
        )
    }
    
    private func showBlankContextMenu(for event: NSEvent) {
        guard let collectionView else { return }
        FileListInteractionCoordinator.showBlankContextMenu(
            for: event,
            on: collectionView,
            actions: interaction.blankMenuActions
        )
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
            return true
        }
        
        if handleArrowKeyNavigation(event) { return true }
        
        if event.keyCode == 120 {
            guard let indexPath = collectionView?.selectionIndexPaths.sorted(by: { $0.item < $1.item }).first else {
                return false
            }
            beginRename(indexPath: indexPath)
            return true
        }
        
        if event.keyCode == 49 {
            guard !event.modifierFlags.contains(.command),
                  !event.modifierFlags.contains(.control),
                  !event.modifierFlags.contains(.option) else { return false }
            guard !effectiveSelectionIDs().isEmpty else { return false }
            interaction.onSpacePreview()
            return true
        }
        
        if event.keyCode == 36 || event.keyCode == 76, let collectionView {
            guard let indexPath = collectionView.selectionIndexPaths.sorted(by: { $0.item < $1.item }).first,
                  indexPath.item >= 0,
                  indexPath.item < displayRows.count else { return false }
            let flags = event.modifierFlags
            if flags.contains(.command), !flags.contains(.control), !flags.contains(.option) {
                onOpenRow?(FileListRowOpenIntent(
                    row: displayRows[indexPath.item],
                    openInDetachedPreview: true
                ))
                return true
            }
            guard !flags.contains(.command),
                  !flags.contains(.control),
                  !flags.contains(.option) else { return false }
            onOpenRow?(FileListRowOpenIntent(row: displayRows[indexPath.item]))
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
        if isRenaming { return true }
        return FileListInteractionCoordinator.handleQuickSearchKeyUp(event: event, interaction: interaction)
    }

    private func handleArrowKeyNavigation(_ event: NSEvent) -> Bool {
        guard let collectionView else { return false }
        let columns = gridColumnCount()
        let current = collectionView.selectionIndexPaths.sorted(by: { $0.item < $1.item }).first
            ?? IndexPath(item: 0, section: 0)
        var nextItem = current.item
        
        switch event.keyCode {
        case 126: nextItem -= columns
        case 125: nextItem += columns
        case 123: nextItem -= 1
        case 124: nextItem += 1
        default: return false
        }
        
        guard nextItem >= 0, nextItem < displayRows.count else { return true }
        let nextPath = IndexPath(item: nextItem, section: 0)
        selectionAnchorItem = nextItem
        collectionView.selectionIndexPaths = [nextPath]
        syncSelectionFromCollection()
        collectionView.scrollToItems(at: [nextPath], scrollPosition: .nearestVerticalEdge)
        return true
    }
}
