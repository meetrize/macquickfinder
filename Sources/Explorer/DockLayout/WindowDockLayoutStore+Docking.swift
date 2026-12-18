import Foundation

extension DockStableInstanceID {
    /// 历史第二 Output 实例 ID（v0.1 起 max=1；仅用于迁移裁剪识别）。
    static let outputSecondary = UUID(uuidString: "A1000000-0000-4000-8000-000000000005")!
}

enum DockFocusResult: Equatable {
    case focused
    case created
    case rejectedOutputLimit
    case rejected
}

extension WindowDockLayoutStore {
    // MARK: - Region queries (P2)

    var bottomOrderedKinds: [PanelKind] {
        bottomOrderedIDs.compactMap { document.instance(for: $0)?.kind }
    }

    var selectedBottomKind: PanelKind? {
        if document.bottom.hostMode == .columns {
            if let column = focusedBottomColumn() {
                return selectedKind(inColumn: column)
            }
            return bottomOrderedKinds.first
        }
        guard let id = document.bottom.tabs?.selectedID else {
            return bottomOrderedKinds.first
        }
        return document.instance(for: id)?.kind ?? bottomOrderedKinds.first
    }

    var isBottomDockVisible: Bool {
        document.bottom.isVisible && !bottomOrderedIDs.isEmpty
    }

    /// 工具栏兼容：任一区域存在可见的 Output。
    var hasVisibleOutput: Bool {
        if isInTrailing(.output) { return true }
        if isBottomDockVisible && bottomOrderedKinds.contains(.output) { return true }
        return false
    }

    /// 任一区域存在可见的 AI 面板。
    var hasVisibleAI: Bool {
        if isInTrailing(.ai) { return true }
        if isBottomDockVisible && bottomOrderedKinds.contains(.ai) { return true }
        return false
    }

    func region(of kind: PanelKind) -> DockRegionID? {
        if isInTrailing(kind) { return .trailing }
        if isInBottom(kind) { return .bottom }
        return nil
    }

    func region(ofInstance id: PanelInstanceID) -> DockRegionID? {
        if trailingOrderedIDs.contains(id) { return .trailing }
        if bottomOrderedIDs.contains(id) { return .bottom }
        return nil
    }

    func outputInstanceCount() -> Int {
        document.instances.values.filter { $0.kind == .output }.count
    }

    // MARK: - Move / focus

    @discardableResult
    func moveKind(_ kind: PanelKind, to region: DockRegionID) -> Bool {
        if kind.isSingleton {
            guard let id = document.instanceID(for: kind) ?? DockStableInstanceID.singleton(for: kind) else {
                return false
            }
            if document.instance(for: id) == nil {
                // 不存在则创建到目标区
                return focusOrCreate(kind, defaultRegion: region) != .rejected
            }
            return moveInstance(id, to: region)
        }

        // Output：移动「当前选中或第一个」实例
        let id: PanelInstanceID? = {
            if let selected = document.trailing.tabs?.selectedID,
               document.instance(for: selected)?.kind == .output {
                return selected
            }
            if document.bottom.hostMode == .columns,
               let column = focusedBottomColumn(),
               let selected = column.tabs.selectedID,
               document.instance(for: selected)?.kind == .output {
                return selected
            }
            if let selected = document.bottom.tabs?.selectedID,
               document.instance(for: selected)?.kind == .output {
                return selected
            }
            return document.instances.values.first { $0.kind == .output }?.id
        }()
        guard let id else { return false }
        return moveInstance(id, to: region)
    }

    @discardableResult
    func moveInstance(_ id: PanelInstanceID, to region: DockRegionID) -> Bool {
        guard let instance = document.instance(for: id) else { return false }
        var doc = document
        removeFromAllHosts(id: id, in: &doc)

        switch region {
        case .trailing:
            appendToTrailing(id, in: &doc, preferTabs: instance.kind.forcesTrailingTabs)
            if instance.kind.forcesTrailingTabs {
                // Output 进右侧时强制 tabs。
                let ids = trailingOrderedIDs(in: doc)
                doc.trailing.hostMode = .tabs
                doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: id)
                doc.trailing.stack = nil
            }
        case .bottom:
            // 底部当前隐藏时：清空休眠宿主槽，只放入本次移入的面板（避免带上隐藏态的终端）。
            if !doc.bottom.isVisible {
                clearBottomHostSlots(in: &doc)
            }
            appendToBottom(id, in: &doc, select: true)
        }

        doc.rememberPreferredRegion(region, for: instance.kind)
        refreshRegionVisibility(&doc)
        replaceDocument(doc)
        return true
    }

    /// 菜单「显示终端」等入口：只保留一个 Output 实例，避免底部出现多个「终端」标签。
    func ensureSingleOutputInstance() {
        let outputIDs = document.instances.values
            .filter { $0.kind == .output }
            .map(\.id)
        guard outputIDs.count > 1 else { return }
        let keep = outputIDs.contains(DockStableInstanceID.output)
            ? DockStableInstanceID.output
            : outputIDs[0]
        for id in outputIDs where id != keep {
            closeInstance(id)
        }
    }

    @discardableResult
    func focusOrCreate(_ kind: PanelKind, defaultRegion: DockRegionID) -> DockFocusResult {
        if kind == .output {
            ensureSingleOutputInstance()
        }
        if let existingRegion = region(of: kind) {
            focusKind(kind, in: existingRegion)
            return .focused
        }

        if kind == .output {
            return addOutputInstance(in: defaultRegion)
        }

        guard let id = DockStableInstanceID.singleton(for: kind) else { return .rejected }
        var doc = document
        let cache = doc.resolvedTrailingSizeCache
        switch kind {
        case .preview:
            doc.upsertInstance(
                PanelInstance(
                    id: id,
                    kind: .preview,
                    isContentCollapsed: false,
                    preferredSize: PanelSizeHint(heightRatio: cache.previewSnippetsSplitRatio)
                )
            )
        case .snippets:
            doc.upsertInstance(PanelInstance(id: id, kind: .snippets))
        case .git:
            doc.upsertInstance(
                PanelInstance(
                    id: id,
                    kind: .git,
                    preferredSize: PanelSizeHint(heightPoints: cache.gitPanelHeight)
                )
            )
        case .ai:
            doc.upsertInstance(PanelInstance(id: id, kind: .ai))
        case .output:
            break
        }

        switch defaultRegion {
        case .trailing:
            appendToTrailing(
                id,
                in: &doc,
                preferTabs: kind.forcesTrailingTabs || doc.trailing.hostMode == .tabs
            )
            if kind.forcesTrailingTabs {
                let ids = trailingOrderedIDs(in: doc)
                doc.trailing.hostMode = .tabs
                doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: id)
                doc.trailing.stack = nil
            }
        case .bottom:
            // 底部隐藏时清掉休眠标签（常见为隐藏态 Output），避免「只开 AI」却带出终端。
            if !doc.bottom.isVisible {
                clearBottomHostSlots(in: &doc)
            }
            appendToBottom(id, in: &doc, select: true)
        }
        doc.rememberPreferredRegion(defaultRegion, for: kind)
        refreshRegionVisibility(&doc)
        replaceDocument(doc)
        return .created
    }

    @discardableResult
    func addOutputInstance(in region: DockRegionID) -> DockFocusResult {
        ensureSingleOutputInstance()
        let count = outputInstanceCount()
        if count >= PanelKind.maxOutputInstances {
            // 已满：聚焦已有（v0.1 单实例策略）
            if let id = document.instances.values.first(where: { $0.kind == .output })?.id {
                if let existing = self.region(ofInstance: id) {
                    focusInstance(id, in: existing)
                } else {
                    // 实例仍在表中但不在宿主：重新挂到目标区
                    var doc = document
                    removeFromAllHosts(id: id, in: &doc)
                    switch region {
                    case .trailing:
                        appendToTrailing(id, in: &doc, preferTabs: true)
                        let ids = trailingOrderedIDs(in: doc)
                        doc.trailing.hostMode = .tabs
                        doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: id)
                        doc.trailing.stack = nil
                    case .bottom:
                        if !doc.bottom.isVisible {
                            clearBottomHostSlots(in: &doc)
                        }
                        appendToBottom(id, in: &doc, select: true)
                    }
                    doc.rememberPreferredRegion(region, for: .output)
                    refreshRegionVisibility(&doc)
                    replaceDocument(doc)
                }
                return .rejectedOutputLimit
            }
            return .rejectedOutputLimit
        }

        let id = DockStableInstanceID.output
        var doc = document
        if doc.instance(for: id) == nil {
            doc.upsertInstance(PanelInstance(id: id, kind: .output))
        }
        removeFromAllHosts(id: id, in: &doc)
        switch region {
        case .trailing:
            appendToTrailing(id, in: &doc, preferTabs: true)
            let ids = trailingOrderedIDs(in: doc)
            doc.trailing.hostMode = .tabs
            doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: id)
            doc.trailing.stack = nil
        case .bottom:
            if !doc.bottom.isVisible {
                clearBottomHostSlots(in: &doc)
            }
            appendToBottom(id, in: &doc, select: true)
        }
        doc.rememberPreferredRegion(region, for: .output)
        refreshRegionVisibility(&doc)
        replaceDocument(doc)
        return .created
    }

    func selectBottomKind(_ kind: PanelKind) {
        guard let id = bottomOrderedIDs.first(where: { document.instance(for: $0)?.kind == kind }) else { return }
        selectBottomInstance(id)
    }

    func focusKind(_ kind: PanelKind, in region: DockRegionID) {
        switch region {
        case .trailing:
            if kind == .output, let id = trailingOrderedIDs.first(where: { document.instance(for: $0)?.kind == .output }) {
                focusInstance(id, in: .trailing)
            } else {
                selectTrailingKind(kind)
                var doc = document
                doc.trailing.isVisible = true
                replaceDocument(doc)
            }
        case .bottom:
            selectBottomKind(kind)
        }
    }

    func hideBottomDock() {
        var doc = document
        doc.bottom.isVisible = false
        replaceDocument(doc)
    }

    /// 关闭某 kind：从所在宿主移除；单例删除实例，Output 删对应实例。
    func closeKind(_ kind: PanelKind) {
        if kind == .output {
            if let id = document.trailing.tabs?.selectedID, document.instance(for: id)?.kind == .output {
                closeInstance(id)
                return
            }
            if document.bottom.hostMode == .columns,
               let column = focusedBottomColumn(),
               let id = column.tabs.selectedID,
               document.instance(for: id)?.kind == .output {
                closeInstance(id)
                return
            }
            if let id = document.bottom.tabs?.selectedID, document.instance(for: id)?.kind == .output {
                closeInstance(id)
                return
            }
            if let id = document.instanceID(for: .output) {
                closeInstance(id)
            }
            return
        }
        switch kind {
        case .preview: setShowPreview(false)
        case .snippets: setShowSnippets(false)
        case .git: setShowGit(false)
        case .ai:
            if let id = document.instanceID(for: .ai) {
                closeInstance(id)
            }
            return
        case .output: break
        }
        // 若在 bottom
        if isInBottom(kind), let id = document.instanceID(for: kind) {
            closeInstance(id)
        }
    }

    func closeInstance(_ id: PanelInstanceID) {
        let closedKind = document.instance(for: id)?.kind
        // 关掉最后一个 Output 实例前询问如何处理运行中 Job。
        if closedKind == .output {
            let otherOutputs = document.instances.values.contains {
                $0.kind == .output && $0.id != id
            }
            if !otherOutputs {
                guard JobStore.shared.confirmCloseOutputPanelIfNeeded() else { return }
            }
        }
        var doc = document
        if let kind = closedKind, let region = region(ofInstance: id) {
            doc.rememberPreferredRegion(region, for: kind)
        }
        removeFromAllHosts(id: id, in: &doc)
        doc.instances.removeValue(forKey: id.uuidString)
        refreshRegionVisibility(&doc)
        replaceDocument(doc)
    }

    // MARK: - Internals

    var bottomOrderedIDs: [PanelInstanceID] {
        bottomOrderedIDs(in: document)
    }

    func bottomOrderedIDs(in doc: WindowDockLayout) -> [PanelInstanceID] {
        if doc.bottom.hostMode == .columns {
            return (doc.bottom.columns ?? []).flatMap(\.tabs.orderedIDs)
        }
        return doc.bottom.tabs?.orderedIDs ?? []
    }

    func isInBottom(_ kind: PanelKind) -> Bool {
        bottomOrderedIDs.contains { document.instance(for: $0)?.kind == kind }
    }

    func focusInstance(_ id: PanelInstanceID, in region: DockRegionID) {
        var doc = document
        switch region {
        case .trailing:
            if doc.trailing.hostMode != .tabs {
                let ids = trailingOrderedIDs(in: doc)
                doc.trailing.hostMode = .tabs
                doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: id)
                doc.trailing.stack = nil
            } else {
                var tabs = doc.trailing.tabs ?? .empty
                tabs.selectedID = id
                doc.trailing.tabs = tabs
            }
            doc.trailing.isVisible = true
        case .bottom:
            if doc.bottom.hostMode == .columns, var columns = doc.bottom.columns {
                if let index = columns.firstIndex(where: { $0.tabs.orderedIDs.contains(id) }) {
                    columns[index].tabs.selectedID = id
                    focusedBottomColumnID = columns[index].id
                    doc.bottom.columns = columns
                }
            } else {
                var tabs = doc.bottom.tabs ?? PanelTabGroup(orderedIDs: bottomOrderedIDs(in: doc), selectedID: id)
                tabs.selectedID = id
                doc.bottom.tabs = tabs
            }
            doc.bottom.isVisible = true
        }
        replaceDocument(doc)
    }

    func removeFromAllHosts(id: PanelInstanceID, in doc: inout WindowDockLayout) {
        if var stack = doc.trailing.stack {
            stack.orderedIDs.removeAll { $0 == id }
            doc.trailing.stack = stack
        }
        if var tabs = doc.trailing.tabs {
            tabs.orderedIDs.removeAll { $0 == id }
            if tabs.selectedID == id { tabs.selectedID = tabs.orderedIDs.first }
            doc.trailing.tabs = tabs
        }
        if var tabs = doc.bottom.tabs {
            tabs.orderedIDs.removeAll { $0 == id }
            if tabs.selectedID == id { tabs.selectedID = tabs.orderedIDs.first }
            doc.bottom.tabs = tabs
        }
        if var columns = doc.bottom.columns {
            for i in columns.indices {
                columns[i].tabs.orderedIDs.removeAll { $0 == id }
                if columns[i].tabs.selectedID == id {
                    columns[i].tabs.selectedID = columns[i].tabs.orderedIDs.first
                }
            }
            columns.removeAll { $0.tabs.orderedIDs.isEmpty }
            if columns.count <= 1 {
                let tabs = columns.first?.tabs ?? .empty
                doc.bottom.hostMode = .tabs
                doc.bottom.tabs = tabs
                doc.bottom.columns = nil
                focusedBottomColumnID = nil
            } else {
                let sum = columns.reduce(0.0) { $0 + $1.widthRatio }
                if sum > 0 {
                    for i in columns.indices {
                        columns[i].widthRatio /= sum
                    }
                }
                doc.bottom.columns = columns
            }
        }
    }

    func appendToTrailing(_ id: PanelInstanceID, in doc: inout WindowDockLayout, preferTabs: Bool) {
        if preferTabs || doc.trailing.hostMode == .tabs {
            var tabs = doc.trailing.tabs ?? PanelTabGroup(orderedIDs: [], selectedID: nil)
            // 合并 stack 中已有 ID
            let existing = trailingOrderedIDs(in: doc)
            tabs.orderedIDs = existing
            if !tabs.orderedIDs.contains(id) {
                tabs.orderedIDs.append(id)
            }
            tabs.selectedID = id
            doc.trailing.hostMode = .tabs
            doc.trailing.tabs = tabs
            doc.trailing.stack = nil
        } else {
            var stack = doc.trailing.stack ?? .empty
            if !stack.orderedIDs.contains(id) {
                stack.orderedIDs.append(id)
            }
            doc.trailing.stack = stack
        }
        doc.trailing.isVisible = true
    }

    /// 清空底部 tabs/columns 宿主槽（不删 instances 表），用于隐藏态搬家。
    func clearBottomHostSlots(in doc: inout WindowDockLayout) {
        doc.bottom.hostMode = .tabs
        doc.bottom.tabs = .empty
        doc.bottom.columns = nil
        focusedBottomColumnID = nil
    }

    func appendToBottom(_ id: PanelInstanceID, in doc: inout WindowDockLayout, select: Bool) {
        if doc.bottom.hostMode == .columns, var columns = doc.bottom.columns, !columns.isEmpty {
            let focusIdx = columns.firstIndex(where: { $0.id == focusedBottomColumnID })
                ?? (columns.count - 1)
            if !columns[focusIdx].tabs.orderedIDs.contains(id) {
                columns[focusIdx].tabs.orderedIDs.append(id)
            }
            if select {
                columns[focusIdx].tabs.selectedID = id
                focusedBottomColumnID = columns[focusIdx].id
            } else if columns[focusIdx].tabs.selectedID == nil {
                columns[focusIdx].tabs.selectedID = columns[focusIdx].tabs.orderedIDs.first
            }
            doc.bottom.columns = columns
            doc.bottom.isVisible = true
            if doc.bottom.regionSize.bottomHeight == nil {
                doc.bottom.regionSize.bottomHeight = 200
            }
            return
        }

        doc.bottom.hostMode = .tabs
        var tabs = doc.bottom.tabs ?? .empty
        if !tabs.orderedIDs.contains(id) {
            tabs.orderedIDs.append(id)
        }
        if select {
            tabs.selectedID = id
        } else if tabs.selectedID == nil {
            tabs.selectedID = tabs.orderedIDs.first
        }
        doc.bottom.tabs = tabs
        doc.bottom.columns = nil
        doc.bottom.isVisible = true
        if doc.bottom.regionSize.bottomHeight == nil {
            doc.bottom.regionSize.bottomHeight = 200
        }
    }

    func refreshRegionVisibility(_ doc: inout WindowDockLayout) {
        let trailingIDs = trailingOrderedIDs(in: doc)
        doc.trailing.isVisible = !trailingIDs.isEmpty
        let bottomIDs = bottomOrderedIDs(in: doc)
        if bottomIDs.isEmpty {
            doc.bottom.isVisible = false
        }
    }
}
