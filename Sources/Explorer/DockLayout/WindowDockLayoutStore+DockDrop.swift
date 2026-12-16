import Foundation

extension WindowDockLayoutStore {
    /// 应用拖放决议（P4）。
    @discardableResult
    func applyDockDrop(_ resolution: DockDropResolution) -> Bool {
        switch resolution {
        case .accept(let action), .snap(let action, _):
            return applyDockDropAction(action)
        case .reject:
            return false
        }
    }

    func resolveDockDrop(
        dragging: DockPanelDragPayload,
        target: DockDropTarget
    ) -> DockDropResolution {
        let columnMap: [DockColumnID: [PanelInstanceID]] = Dictionary(
            uniqueKeysWithValues: bottomColumns.map { ($0.id, $0.tabs.orderedIDs) }
        )
        return DockDropResolver.resolve(
            dragging: dragging,
            sourceRegion: region(ofInstance: dragging.instanceID),
            target: target,
            trailingHostMode: trailingHostMode,
            bottomHostMode: bottomHostMode,
            trailingIDs: trailingOrderedIDs,
            bottomIDs: document.bottom.hostMode == .columns ? [] : (document.bottom.tabs?.orderedIDs ?? []),
            bottomColumnIDs: columnMap
        )
    }

    func reorderBottom(orderedIDs: [PanelInstanceID], columnID: DockColumnID? = nil) {
        var doc = document
        if doc.bottom.hostMode == .columns, var columns = doc.bottom.columns {
            guard let columnID,
                  let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
            let current = Set(columns[index].tabs.orderedIDs)
            let next = orderedIDs.filter { current.contains($0) }
            guard Set(next) == current, next.count == current.count else { return }
            var selected = columns[index].tabs.selectedID
            if selected == nil || !next.contains(selected!) {
                selected = next.first
            }
            columns[index].tabs = PanelTabGroup(orderedIDs: next, selectedID: selected)
            doc.bottom.columns = columns
            replaceDocument(doc)
            return
        }

        let current = Set(doc.bottom.tabs?.orderedIDs ?? [])
        let next = orderedIDs.filter { current.contains($0) }
        guard Set(next) == current, next.count == current.count else { return }
        var selected = doc.bottom.tabs?.selectedID
        if selected == nil || !next.contains(selected!) {
            selected = next.first
        }
        doc.bottom.tabs = PanelTabGroup(orderedIDs: next, selectedID: selected)
        replaceDocument(doc)
    }

    /// 跨区或区内插入：`before == nil` 追加到末尾。
    @discardableResult
    func moveInstance(
        _ id: PanelInstanceID,
        to region: DockRegionID,
        before beforeID: PanelInstanceID?,
        columnID: DockColumnID? = nil
    ) -> Bool {
        guard document.instance(for: id) != nil else { return false }
        let source = self.region(ofInstance: id)

        // 同区重排
        if source == region {
            switch region {
            case .trailing:
                let next = Self.insert(id, into: trailingOrderedIDs.filter { $0 != id }, before: beforeID)
                reorderTrailing(orderedIDs: next)
                return true
            case .bottom:
                if document.bottom.hostMode == .columns {
                    // 列内重排或跨列：先从所有列移除再插入目标列
                    return moveWithinBottomColumns(id, before: beforeID, columnID: columnID)
                }
                let current = document.bottom.tabs?.orderedIDs ?? []
                let next = Self.insert(id, into: current.filter { $0 != id }, before: beforeID)
                reorderBottom(orderedIDs: next, columnID: nil)
                return true
            }
        }

        var doc = document
        removeFromAllHosts(id: id, in: &doc)
        switch region {
        case .trailing:
            insertIntoTrailing(id, before: beforeID, in: &doc)
            let kind = document.instance(for: id)?.kind ?? doc.instance(for: id)?.kind
            if kind?.forcesTrailingTabs == true {
                let ids = trailingOrderedIDs(in: doc)
                doc.trailing.hostMode = .tabs
                doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: id)
                doc.trailing.stack = nil
            }
        case .bottom:
            // 与 moveInstance(to:) 一致：隐藏态搬家不带上休眠槽里的其它面板。
            if !doc.bottom.isVisible {
                clearBottomHostSlots(in: &doc)
            }
            insertIntoBottom(id, before: beforeID, columnID: columnID, in: &doc)
        }
        refreshRegionVisibility(&doc)
        replaceDocument(doc)
        return true
    }

    // MARK: - Private

    private func applyDockDropAction(_ action: DockDropAction) -> Bool {
        switch action {
        case .reorderTrailing(let orderedIDs):
            reorderTrailing(orderedIDs: orderedIDs)
            return true
        case .reorderBottom(let columnID, let orderedIDs):
            reorderBottom(orderedIDs: orderedIDs, columnID: columnID)
            return true
        case .moveToTrailing(let id, let before):
            return moveInstance(id, to: .trailing, before: before)
        case .moveToBottom(let id, let columnID, let before):
            return moveInstance(id, to: .bottom, before: before, columnID: columnID)
        }
    }

    private func moveWithinBottomColumns(
        _ id: PanelInstanceID,
        before beforeID: PanelInstanceID?,
        columnID: DockColumnID?
    ) -> Bool {
        var doc = document
        guard var columns = doc.bottom.columns, !columns.isEmpty else { return false }
        let targetIdx = columns.firstIndex(where: { $0.id == columnID })
            ?? columns.firstIndex(where: { $0.tabs.orderedIDs.contains(id) })
            ?? (columns.count - 1)

        for i in columns.indices {
            columns[i].tabs.orderedIDs.removeAll { $0 == id }
            if columns[i].tabs.selectedID == id {
                columns[i].tabs.selectedID = columns[i].tabs.orderedIDs.first
            }
        }
        let nonEmpty = columns.filter { !$0.tabs.orderedIDs.isEmpty }
        if !nonEmpty.isEmpty {
            columns = nonEmpty
        }

        guard columns.indices.contains(targetIdx) || !columns.isEmpty else { return false }
        let idx = min(targetIdx, columns.count - 1)
        var tabs = columns[idx].tabs.orderedIDs
        tabs = Self.insert(id, into: tabs.filter { $0 != id }, before: beforeID)
        columns[idx].tabs.orderedIDs = tabs
        columns[idx].tabs.selectedID = id
        focusedBottomColumnID = columns[idx].id

        if columns.count <= 1 {
            doc.bottom.hostMode = .tabs
            doc.bottom.tabs = columns.first?.tabs ?? PanelTabGroup(orderedIDs: [id], selectedID: id)
            doc.bottom.columns = nil
            focusedBottomColumnID = nil
        } else {
            let sum = columns.reduce(0.0) { $0 + $1.widthRatio }
            if sum > 0 {
                for i in columns.indices { columns[i].widthRatio /= sum }
            }
            doc.bottom.columns = columns
        }
        doc.bottom.isVisible = true
        replaceDocument(doc)
        return true
    }

    private func insertIntoTrailing(
        _ id: PanelInstanceID,
        before beforeID: PanelInstanceID?,
        in doc: inout WindowDockLayout
    ) {
        let preferTabs = doc.trailing.hostMode == .tabs
            || doc.instance(for: id)?.kind.forcesTrailingTabs == true
        let existing = trailingOrderedIDs(in: doc).filter { $0 != id }
        let ordered = Self.insert(id, into: existing, before: beforeID)
        if preferTabs || doc.trailing.hostMode == .tabs {
            doc.trailing.hostMode = .tabs
            doc.trailing.tabs = PanelTabGroup(orderedIDs: ordered, selectedID: id)
            doc.trailing.stack = nil
        } else {
            doc.trailing.hostMode = .stack
            doc.trailing.stack = PanelStack(orderedIDs: ordered)
            doc.trailing.tabs = nil
        }
        doc.trailing.isVisible = true
    }

    private func insertIntoBottom(
        _ id: PanelInstanceID,
        before beforeID: PanelInstanceID?,
        columnID: DockColumnID?,
        in doc: inout WindowDockLayout
    ) {
        if doc.bottom.hostMode == .columns, var columns = doc.bottom.columns, !columns.isEmpty {
            let focusIdx = columns.firstIndex(where: { $0.id == columnID })
                ?? columns.firstIndex(where: { $0.id == focusedBottomColumnID })
                ?? (columns.count - 1)
            var tabs = columns[focusIdx].tabs.orderedIDs.filter { $0 != id }
            tabs = Self.insert(id, into: tabs, before: beforeID)
            columns[focusIdx].tabs.orderedIDs = tabs
            columns[focusIdx].tabs.selectedID = id
            focusedBottomColumnID = columns[focusIdx].id
            doc.bottom.columns = columns
            doc.bottom.isVisible = true
            if doc.bottom.regionSize.bottomHeight == nil {
                doc.bottom.regionSize.bottomHeight = 200
            }
            return
        }

        doc.bottom.hostMode = .tabs
        var ordered = (doc.bottom.tabs?.orderedIDs ?? []).filter { $0 != id }
        ordered = Self.insert(id, into: ordered, before: beforeID)
        doc.bottom.tabs = PanelTabGroup(orderedIDs: ordered, selectedID: id)
        doc.bottom.columns = nil
        doc.bottom.isVisible = true
        if doc.bottom.regionSize.bottomHeight == nil {
            doc.bottom.regionSize.bottomHeight = 200
        }
    }

    private static func insert(
        _ id: PanelInstanceID,
        into ids: [PanelInstanceID],
        before: PanelInstanceID?
    ) -> [PanelInstanceID] {
        var next = ids
        if let before, let idx = next.firstIndex(of: before) {
            next.insert(id, at: idx)
        } else {
            next.append(id)
        }
        return next
    }
}
