import Combine
import Foundation

extension Notification.Name {
    /// 停靠布局 JSON 已写入 UserDefaults；其它窗口的 Store 应重新加载。
    static let dockLayoutDidChange = Notification.Name("dockLayoutDidChange")
}

/// `WindowDockLayout` 的加载 / 迁移 / 持久化与 trailing/bottom 变更入口。
@MainActor
final class WindowDockLayoutStore: ObservableObject {
    /// 不用 `@Published`：其 objectWillChange 在 willSet 触发，订阅方会读到旧 document。
    private(set) var document: WindowDockLayout {
        didSet { objectWillChange.send() }
    }

    private let defaults: UserDefaults
    private var isPersisting = false
    private var isApplyingExternalDocument = false
    private var cancellables = Set<AnyCancellable>()

    /// 底部分栏时的焦点列（非持久；点击标签时更新）。
    var focusedBottomColumnID: DockColumnID?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.document = Self.loadOrMigrate(defaults: defaults)
        NotificationCenter.default.publisher(for: .dockLayoutDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                guard let self else { return }
                if notification.object as AnyObject? === self { return }
                self.reloadFromDefaultsIfNeeded()
            }
            .store(in: &cancellables)
    }

    private func reloadFromDefaultsIfNeeded() {
        guard let data = defaults.data(forKey: AppPreferences.Layout.dockLayoutV1),
              let decoded = try? JSONDecoder().decode(WindowDockLayout.self, from: data)
        else { return }
        let normalized = DockLayoutValidator.normalized(decoded)
        guard normalized != document else { return }
        isApplyingExternalDocument = true
        document = normalized
        isApplyingExternalDocument = false
    }

    /// 替换整份文档并持久化。
    func replaceDocument(_ layout: WindowDockLayout) {
        document = DockLayoutValidator.normalized(layout)
        if document.bottom.hostMode != .columns {
            focusedBottomColumnID = nil
        } else if let focused = focusedBottomColumnID,
                  !(document.bottom.columns ?? []).contains(where: { $0.id == focused }) {
            focusedBottomColumnID = document.bottom.columns?.first?.id
        }
        persist()
    }

    // MARK: - Trailing facade

    var trailingHostMode: PanelHostMode {
        let mode = document.trailing.hostMode
        return mode == .tabs ? .tabs : .stack
    }

    /// 右侧当前有序 kind（P2 起含 output）。
    var trailingOrderedKinds: [PanelKind] {
        trailingOrderedIDs.compactMap { id in document.instance(for: id)?.kind }
    }

    var selectedTrailingKind: PanelKind? {
        guard trailingHostMode == .tabs else { return trailingOrderedKinds.first }
        guard let selectedID = document.trailing.tabs?.selectedID,
              let kind = document.instance(for: selectedID)?.kind else {
            return trailingOrderedKinds.first
        }
        return kind
    }

    var showPreview: Bool { document.hasKind(.preview) && isInTrailing(.preview) }
    var showSnippets: Bool { document.hasKind(.snippets) && isInTrailing(.snippets) }
    var showGit: Bool { document.hasKind(.git) && isInTrailing(.git) }

    var previewPanelWidth: Double {
        document.trailing.regionSize.trailingWidth ?? 320
    }

    var previewSnippetsSplitRatio: Double {
        if let id = document.instanceID(for: .preview),
           let ratio = document.instance(for: id)?.preferredSize.heightRatio {
            return ratio
        }
        return document.resolvedTrailingSizeCache.previewSnippetsSplitRatio
    }

    var gitPanelHeight: Double {
        if let id = document.instanceID(for: .git),
           let points = document.instance(for: id)?.preferredSize.heightPoints {
            return points
        }
        return document.resolvedTrailingSizeCache.gitPanelHeight
    }

    var isPreviewContentCollapsed: Bool {
        collapsed(for: .preview) ?? document.resolvedTrailingSizeCache.previewCollapsed
    }

    var isSnippetsContentCollapsed: Bool {
        collapsed(for: .snippets) ?? document.resolvedTrailingSizeCache.snippetsCollapsed
    }

    var isGitContentCollapsed: Bool {
        collapsed(for: .git) ?? document.resolvedTrailingSizeCache.gitCollapsed
    }

    var isAIContentCollapsed: Bool {
        collapsed(for: .ai) ?? false
    }

    func setShowPreview(_ visible: Bool) {
        setTrailingKind(.preview, visible: visible)
    }

    func setShowSnippets(_ visible: Bool) {
        setTrailingKind(.snippets, visible: visible)
    }

    func setShowGit(_ visible: Bool) {
        setTrailingKind(.git, visible: visible)
    }

    func setPreviewPanelWidth(_ width: Double) {
        var doc = document
        doc.trailing.regionSize.trailingWidth = width
        replaceDocument(doc)
    }

    func setPreviewSnippetsSplitRatio(_ ratio: Double) {
        var doc = document
        var cache = doc.resolvedTrailingSizeCache
        cache.previewSnippetsSplitRatio = ratio
        doc.trailingSizeCache = cache
        if let id = doc.instanceID(for: .preview), var instance = doc.instance(for: id) {
            instance.preferredSize.heightRatio = ratio
            doc.upsertInstance(instance)
        }
        replaceDocument(doc)
    }

    func setGitPanelHeight(_ height: Double) {
        var doc = document
        var cache = doc.resolvedTrailingSizeCache
        cache.gitPanelHeight = height
        doc.trailingSizeCache = cache
        if let id = doc.instanceID(for: .git), var instance = doc.instance(for: id) {
            instance.preferredSize.heightPoints = height
            doc.upsertInstance(instance)
        }
        replaceDocument(doc)
    }

    /// AI / Output 等在 stack 中的偏好高度（points）；无记录时返回 nil。
    func preferredHeightPoints(for kind: PanelKind) -> Double? {
        guard let id = document.instanceID(for: kind) else { return nil }
        return document.instance(for: id)?.preferredSize.heightPoints
    }

    func setPreferredHeightPoints(_ height: Double, for kind: PanelKind) {
        var doc = document
        guard let id = doc.instanceID(for: kind), var instance = doc.instance(for: id) else { return }
        instance.preferredSize.heightPoints = height
        doc.upsertInstance(instance)
        replaceDocument(doc)
    }

    func setPreviewContentCollapsed(_ collapsed: Bool) {
        setCollapsed(.preview, collapsed)
    }

    func setSnippetsContentCollapsed(_ collapsed: Bool) {
        setCollapsed(.snippets, collapsed)
    }

    func setGitContentCollapsed(_ collapsed: Bool) {
        setCollapsed(.git, collapsed)
    }

    func setAIContentCollapsed(_ collapsed: Bool) {
        setCollapsed(.ai, collapsed)
    }

    func persistLastCombination(preview: Bool, snippets: Bool, git: Bool) {
        var doc = document
        doc.lastTrailingDesired = TrailingDesiredSnapshot(
            preview: preview,
            snippets: snippets,
            git: git
        )
        replaceDocument(doc)
    }

    func loadLastCombination() -> TrailingDesiredSnapshot {
        document.lastTrailingDesired
    }

    func applyTrailingCombination(_ desired: TrailingDesiredSnapshot) {
        var doc = document
        syncTrailingKinds(
            in: &doc,
            preview: desired.preview,
            snippets: desired.snippets,
            git: desired.git
        )
        replaceDocument(doc)
    }

    /// P1：右侧 `stack` ↔ `tabs`（禁止 columns）。
    func setTrailingHostMode(_ mode: PanelHostMode) {
        guard mode == .stack || mode == .tabs else { return }
        var doc = document
        let ids = trailingOrderedIDs(in: doc)
        guard !ids.isEmpty else {
            doc.trailing.hostMode = mode
            replaceDocument(doc)
            return
        }

        if mode == .tabs {
            let selected = preferredTabSelection(from: ids, in: doc)
            doc.trailing.hostMode = .tabs
            doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: selected)
            doc.trailing.stack = nil
            doc.trailing.columns = nil
            // Tabs 下选中面板强制展开内容，避免只剩标题条。
            if let selected, var instance = doc.instance(for: selected) {
                instance.isContentCollapsed = false
                doc.upsertInstance(instance)
            }
        } else {
            doc.trailing.hostMode = .stack
            doc.trailing.stack = PanelStack(orderedIDs: ids)
            doc.trailing.tabs = nil
            doc.trailing.columns = nil
        }
        doc.trailing.isVisible = true
        replaceDocument(doc)
    }

    func selectTrailingKind(_ kind: PanelKind) {
        guard kind != .output else { return }
        guard let id = document.instanceID(for: kind) ?? DockStableInstanceID.singleton(for: kind) else { return }
        if trailingHostMode != .tabs {
            setTrailingHostMode(.tabs)
        }
        var doc = document
        guard trailingOrderedIDs(in: doc).contains(id) else { return }
        var tabs = doc.trailing.tabs ?? PanelTabGroup(orderedIDs: trailingOrderedIDs(in: doc), selectedID: id)
        tabs.selectedID = id
        doc.trailing.tabs = tabs
        if var instance = doc.instance(for: id) {
            instance.isContentCollapsed = false
            doc.upsertInstance(instance)
        }
        replaceDocument(doc)
    }

    /// 按完整有序 ID 列表重排（须与当前集合一致）。
    func reorderTrailing(orderedIDs: [PanelInstanceID]) {
        var doc = document
        let current = Set(trailingOrderedIDs(in: doc))
        let next = orderedIDs.filter { current.contains($0) }
        guard Set(next) == current, next.count == current.count, !next.isEmpty else { return }
        applyTrailingOrder(next, to: &doc)
        replaceDocument(doc)
    }

    func reorderTrailingKinds(_ kinds: [PanelKind]) {
        let idByKind: [PanelKind: PanelInstanceID] = Dictionary(
            uniqueKeysWithValues: trailingOrderedIDs.compactMap { id in
                guard let kind = document.instance(for: id)?.kind else { return nil }
                return (kind, id)
            }
        )
        let orderedIDs = kinds.compactMap { idByKind[$0] }
        reorderTrailing(orderedIDs: orderedIDs)
    }

    func moveTrailingKind(_ kind: PanelKind, offset: Int) {
        guard offset == -1 || offset == 1 else { return }
        var ids = trailingOrderedIDs
        guard let id = document.instanceID(for: kind),
              let index = ids.firstIndex(of: id) else { return }
        let target = index + offset
        guard ids.indices.contains(target) else { return }
        ids.swapAt(index, target)
        reorderTrailing(orderedIDs: ids)
    }

    // MARK: - Bottom / Output facade

    /// 兼容旧调用：等同 `isBottomDockVisible`。
    var isOutputPanelVisible: Bool { isBottomDockVisible }

    var outputPanelHeight: Double {
        document.bottom.regionSize.bottomHeight ?? 200
    }

    var isOutputPanelContentCollapsed: Bool {
        document.bottom.regionSize.isBottomContentCollapsed ?? false
    }

    func setOutputPanelVisible(_ visible: Bool) {
        var doc = document
        if visible {
            // 仅「显示终端」时挂载 Output；隐藏底栏不得顺带 ensure，否则会把休眠终端塞回标签槽。
            ensureOutputInstance(in: &doc)
            if doc.bottom.tabs == nil || (doc.bottom.tabs?.orderedIDs.isEmpty ?? true) {
                doc.bottom.tabs = PanelTabGroup(
                    orderedIDs: [DockStableInstanceID.output],
                    selectedID: DockStableInstanceID.output
                )
            }
            doc.bottom.isVisible = true
        } else {
            doc.bottom.isVisible = false
        }
        replaceDocument(doc)
    }

    func setOutputPanelHeight(_ height: Double) {
        var doc = document
        doc.bottom.regionSize.bottomHeight = height
        replaceDocument(doc)
    }

    func setOutputPanelContentCollapsed(_ collapsed: Bool) {
        var doc = document
        doc.bottom.regionSize.isBottomContentCollapsed = collapsed
        replaceDocument(doc)
    }

    func setRightPanelAutoHide(_ autoHide: Bool) {
        var doc = document
        doc.rightPanelAutoHide = autoHide
        replaceDocument(doc)
    }

    // MARK: - Private

    func isInTrailing(_ kind: PanelKind) -> Bool {
        // Output 可多实例：任一实例在 trailing 即视为在右侧。
        if kind == .output {
            return trailingOrderedIDs.contains { document.instance(for: $0)?.kind == .output }
        }
        guard let id = document.instanceID(for: kind) else { return false }
        return trailingOrderedIDs.contains(id)
    }

    private func collapsed(for kind: PanelKind) -> Bool? {
        guard let id = document.instanceID(for: kind) else { return nil }
        return document.instance(for: id)?.isContentCollapsed
    }

    private func setCollapsed(_ kind: PanelKind, _ collapsed: Bool) {
        var doc = document
        var cache = doc.resolvedTrailingSizeCache
        switch kind {
        case .preview: cache.previewCollapsed = collapsed
        case .snippets: cache.snippetsCollapsed = collapsed
        case .git: cache.gitCollapsed = collapsed
        case .output, .ai: break
        }
        doc.trailingSizeCache = cache
        if let id = doc.instanceID(for: kind), var instance = doc.instance(for: id) {
            instance.isContentCollapsed = collapsed
            doc.upsertInstance(instance)
        }
        replaceDocument(doc)
    }

    var trailingOrderedIDs: [PanelInstanceID] {
        trailingOrderedIDs(in: document)
    }

    func trailingOrderedIDs(in doc: WindowDockLayout) -> [PanelInstanceID] {
        switch doc.trailing.hostMode {
        case .tabs:
            return doc.trailing.tabs?.orderedIDs ?? []
        case .stack, .columns:
            return doc.trailing.stack?.orderedIDs ?? []
        }
    }

    private func preferredTabSelection(
        from ids: [PanelInstanceID],
        in doc: WindowDockLayout
    ) -> PanelInstanceID? {
        if let current = doc.trailing.tabs?.selectedID, ids.contains(current) {
            return current
        }
        for id in ids {
            if doc.instance(for: id)?.isContentCollapsed == false {
                return id
            }
        }
        return ids.first
    }

    private func applyTrailingOrder(_ ids: [PanelInstanceID], to doc: inout WindowDockLayout) {
        if doc.trailing.hostMode == .tabs {
            var selected = doc.trailing.tabs?.selectedID
            if selected == nil || !ids.contains(selected!) {
                selected = ids.first
            }
            doc.trailing.tabs = PanelTabGroup(orderedIDs: ids, selectedID: selected)
            doc.trailing.stack = nil
        } else {
            doc.trailing.hostMode = .stack
            doc.trailing.stack = PanelStack(orderedIDs: ids)
            doc.trailing.tabs = nil
        }
        doc.trailing.columns = nil
        doc.trailing.isVisible = !ids.isEmpty
    }

    private func setTrailingKind(_ kind: PanelKind, visible: Bool) {
        var doc = document
        var preview = showPreview
        var snippets = showSnippets
        var git = showGit
        switch kind {
        case .preview: preview = visible
        case .snippets: snippets = visible
        case .git: git = visible
        case .output, .ai: break
        }
        syncTrailingKinds(in: &doc, preview: preview, snippets: snippets, git: git)
        replaceDocument(doc)
    }

    private func syncTrailingKinds(
        in doc: inout WindowDockLayout,
        preview: Bool,
        snippets: Bool,
        git: Bool
    ) {
        let cache = doc.resolvedTrailingSizeCache
        let hostMode: PanelHostMode = doc.trailing.hostMode == .tabs ? .tabs : .stack
        let previousOrder = trailingOrderedIDs(in: doc)

        func ensure(
            _ kind: PanelKind,
            id: PanelInstanceID,
            collapsed: Bool,
            size: PanelSizeHint
        ) {
            if var existing = doc.instance(for: id) {
                existing.isContentCollapsed = collapsed
                if size.heightRatio != nil { existing.preferredSize.heightRatio = size.heightRatio }
                if size.heightPoints != nil { existing.preferredSize.heightPoints = size.heightPoints }
                doc.upsertInstance(existing)
            } else {
                doc.upsertInstance(
                    PanelInstance(
                        id: id,
                        kind: kind,
                        isContentCollapsed: collapsed,
                        preferredSize: size
                    )
                )
            }
        }

        var desired: [(PanelKind, PanelInstanceID)] = []
        if preview {
            ensure(
                .preview,
                id: DockStableInstanceID.preview,
                collapsed: cache.previewCollapsed,
                size: PanelSizeHint(heightRatio: cache.previewSnippetsSplitRatio)
            )
            desired.append((.preview, DockStableInstanceID.preview))
        } else if let id = doc.instanceID(for: .preview) {
            doc.removeInstance(id: id)
        }

        if snippets {
            ensure(
                .snippets,
                id: DockStableInstanceID.snippets,
                collapsed: cache.snippetsCollapsed,
                size: .empty
            )
            desired.append((.snippets, DockStableInstanceID.snippets))
        } else if let id = doc.instanceID(for: .snippets) {
            doc.removeInstance(id: id)
        }

        if git {
            ensure(
                .git,
                id: DockStableInstanceID.git,
                collapsed: cache.gitCollapsed,
                size: PanelSizeHint(heightPoints: cache.gitPanelHeight)
            )
            desired.append((.git, DockStableInstanceID.git))
        } else if let id = doc.instanceID(for: .git) {
            doc.removeInstance(id: id)
        }

        let desiredIDs = Set(desired.map(\.1))
        // Preview/Snippets/Git 由本函数同步；Output / AI 等其它 trailing 标签须保留，
        // 否则工具栏开预览会整表重写右侧顺序，把已在右侧的 AI 顶掉。
        var ordered: [PanelInstanceID] = []
        for id in previousOrder {
            if desiredIDs.contains(id) {
                ordered.append(id)
                continue
            }
            guard let kind = doc.instance(for: id)?.kind else { continue }
            switch kind {
            case .preview, .snippets, .git:
                continue
            case .output, .ai:
                ordered.append(id)
            }
        }
        for (_, id) in desired where !ordered.contains(id) {
            ordered.append(id)
        }

        doc.trailing.hostMode = hostMode
        applyTrailingOrder(ordered, to: &doc)
        if hostMode == .tabs, let added = ordered.last(where: { !previousOrder.contains($0) }) {
            var tabs = doc.trailing.tabs ?? PanelTabGroup(orderedIDs: ordered, selectedID: added)
            tabs.selectedID = added
            doc.trailing.tabs = tabs
        }
    }

    private func ensureOutputInstance(in doc: inout WindowDockLayout) {
        if doc.instance(for: DockStableInstanceID.output) == nil {
            doc.upsertInstance(PanelInstance(id: DockStableInstanceID.output, kind: .output))
        }
        let outputID = DockStableInstanceID.output
        let alreadyHosted = bottomOrderedIDs(in: doc).contains(outputID)
            || trailingOrderedIDs(in: doc).contains(outputID)
        guard !alreadyHosted else { return }

        if doc.bottom.hostMode == .columns, var columns = doc.bottom.columns, !columns.isEmpty {
            let idx = columns.count - 1
            columns[idx].tabs.orderedIDs.append(outputID)
            columns[idx].tabs.selectedID = columns[idx].tabs.selectedID ?? outputID
            doc.bottom.columns = columns
            return
        }

        doc.bottom.hostMode = .tabs
        var tabs = doc.bottom.tabs ?? .empty
        if !tabs.orderedIDs.contains(outputID) {
            tabs.orderedIDs.append(outputID)
        }
        tabs.selectedID = tabs.selectedID ?? outputID
        doc.bottom.tabs = tabs
        doc.bottom.columns = nil
    }

    private func persist() {
        guard !isPersisting, !isApplyingExternalDocument else { return }
        isPersisting = true
        defer { isPersisting = false }
        do {
            let data = try JSONEncoder().encode(document)
            UserDefaultsStorage.set(data, forKey: AppPreferences.Layout.dockLayoutV1, in: defaults)
            NotificationCenter.default.post(name: .dockLayoutDidChange, object: self)
        } catch {
            assertionFailure("Failed to encode WindowDockLayout: \(error)")
        }
    }

    private static func loadOrMigrate(defaults: UserDefaults) -> WindowDockLayout {
        if let data = defaults.data(forKey: AppPreferences.Layout.dockLayoutV1) {
            do {
                let decoded = try JSONDecoder().decode(WindowDockLayout.self, from: data)
                return DockLayoutValidator.normalized(decoded)
            } catch {
                // 损坏则尝试 legacy 重建
            }
        }

        let migrated: WindowDockLayout
        if defaults.object(forKey: AppPreferences.Layout.showPreview) != nil
            || defaults.object(forKey: AppPreferences.Panels.outputVisible) != nil
            || defaults.object(forKey: AppPreferences.Layout.previewPanelWidth) != nil {
            migrated = DockLayoutMigration.buildFromLegacyKeys(defaults: defaults)
        } else {
            migrated = .makeDefault()
        }

        if let data = try? JSONEncoder().encode(migrated) {
            UserDefaultsStorage.set(data, forKey: AppPreferences.Layout.dockLayoutV1, in: defaults)
        }
        return migrated
    }
}
