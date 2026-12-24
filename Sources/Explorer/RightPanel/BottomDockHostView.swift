import FileList
import SwiftUI

/// 底部停靠区宿主：tabs 或多列 columns；Output / Preview / Snippets / Git 与右侧同内容。
struct BottomDockHostView: View {
    @ObservedObject var layout: ExplorerWindowLayoutState
    @ObservedObject var chrome: ExplorerPaneChromeState
    @ObservedObject var gitStatusStore: GitStatusStore

    let hostWindowID: UUID
    let paneID: ExplorerPaneID
    @Binding var selection: Set<FileItem.ID>
    let items: [FileItem]
    let cwd: String
    let sortOrder: SortOrder
    let showHiddenFiles: Bool
    let autoCalculateDirectorySizes: Bool
    let directoryMetadataOverlay: DirectoryMetadataOverlay
    let executionContext: OutputExecutionContext
    let containerHeight: CGFloat
    let maxPanelHeight: CGFloat
    let onNavigateToDirectory: (String) -> Void
    let onOpenItem: (FileItem) -> Void
    let onOpenTerminalAtPath: (String) -> Void
    let onRevealGitPath: (String) -> Void

    @ObservedObject private var jobStore = JobStore.shared
    @State private var targetedInstanceID: PanelInstanceID?
    @State private var targetedRegionColumnID: DockColumnID?
    @State private var isHostRegionTargeted = false
    /// 拖中高度，松手再写 Store，避免每帧持久化。
    @State private var dragPanelHeight: CGFloat?
    /// 拖中列宽比，松手再 `applyBottomColumnWidthRatios`。
    @State private var dragColumnWidthRatios: [Double]?

    private var store: WindowDockLayoutStore { layout.dockStore }
    /// AI 全屏时主区已有对话实例，底栏不再挂 AI 标签，避免双份面板。
    private var kinds: [PanelKind] {
        let ordered = store.bottomOrderedKinds
        guard layout.isAIFullscreen else { return ordered }
        return ordered.filter { $0 != .ai }
    }
    private var isColumns: Bool { store.bottomHostMode == .columns }

    private var displaySelectedBottomKind: PanelKind? {
        let selected = store.selectedBottomKind
        if layout.isAIFullscreen, selected == .ai {
            return kinds.first
        }
        return selected
    }

    private var effectivePanelHeight: CGFloat {
        dragPanelHeight ?? CGFloat(layout.outputPanelHeight)
    }

    private var effectiveColumnWidthRatios: [Double] {
        dragColumnWidthRatios ?? store.bottomColumns.map(\.widthRatio)
    }

    var body: some View {
        Group {
            if !layout.isBottomDockVisible || kinds.isEmpty {
                EmptyView()
            } else {
                // 一律走宿主标签/分栏：仅终端时也是一枚标签（关闭在标签上），
                // 不再使用 Output 自带 windowBottom 总控 chrome（折叠/关闭/「终端」条）。
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        if isColumns {
                            columnsBody(availableWidth: geo.size.width)
                        } else {
                            tabsBody(availableWidth: geo.size.width)
                        }
                    }
                    .frame(width: geo.size.width, height: bottomHostHeight)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .dockDropHighlight(isHostRegionTargeted && !isColumns)
                    .onDrop(
                        of: DockPanelDragPayload.readableTypes,
                        delegate: DockPanelDropDelegate(
                            target: .bottomRegion(columnID: nil),
                            store: store,
                            isTargeted: $isHostRegionTargeted
                        )
                    )
                    .overlay(alignment: .top) {
                        // 容器级高度拖拽；面板关闭只在标签 × 上。
                        OutputPanelResizeHandle(
                            panelHeight: effectivePanelHeight,
                            minHeight: OutputPanelMetrics.minimumExpandedChromeHeight,
                            maxHeight: maxPanelHeight,
                            onHeightChange: { dragPanelHeight = $0 },
                            onDragEnded: { finalHeight in
                                layout.outputPanelHeight = Double(finalHeight)
                                dragPanelHeight = nil
                            }
                        )
                        .frame(height: OutputPanelMetrics.resizeHandleHitHeight)
                        .offset(y: -OutputPanelMetrics.resizeHandleHitHeight / 2)
                        .zIndex(1)
                    }
                }
                .frame(height: bottomHostHeight)
                .onAppear {
                    store.ensureSingleOutputInstance()
                }
            }
        }
    }

    private var bottomHostHeight: CGFloat {
        OutputPanelMetrics.clampedPanelHeight(
            desired: effectivePanelHeight,
            containerHeight: containerHeight,
            isContentCollapsed: layout.isOutputPanelContentCollapsed
        )
    }

    private func tabsBody(availableWidth: CGFloat) -> some View {
        let tabPairs = visibleBottomTabPairs(
            instanceIDs: store.bottomOrderedIDs,
            kinds: store.bottomOrderedKinds
        )
        return VStack(spacing: 0) {
            bottomChromeBar(
                kinds: tabPairs.map(\.1),
                columnID: nil,
                availableWidth: availableWidth,
                instanceIDs: tabPairs.map(\.0)
            )
            panelBody(for: displaySelectedBottomKind, panelWidth: availableWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
    }

    private func visibleBottomTabPairs(
        instanceIDs: [PanelInstanceID],
        kinds: [PanelKind]
    ) -> [(PanelInstanceID, PanelKind)] {
        zip(instanceIDs, kinds).filter { !layout.isAIFullscreen || $0.1 != .ai }
    }

    private func columnsBody(availableWidth: CGFloat) -> some View {
        let columns = store.bottomColumns
        let ratios = effectiveColumnWidthRatios
        let dividerCount = max(columns.count - 1, 0)
        let dividerWidth = PanelResizeHandleMetrics.hitExtent
        let dividerTotal = CGFloat(dividerCount) * dividerWidth
        let contentWidth = max(availableWidth - dividerTotal, 1)

        return HStack(spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                if index > 0 {
                    columnDivider(leftIndex: index - 1, columns: columns, totalWidth: contentWidth)
                }
                let ratio = ratios.indices.contains(index) ? ratios[index] : column.widthRatio
                let width = max(
                    WindowDockLayoutStore.minimumBottomColumnWidth,
                    contentWidth * CGFloat(ratio)
                )
                columnPane(column, availableWidth: availableWidth, width: width)
                    .frame(width: width)
            }
        }
    }

    private func columnPane(
        _ column: PanelColumn,
        availableWidth: CGFloat,
        width: CGFloat
    ) -> some View {
        let tabPairs = visibleBottomTabPairs(
            instanceIDs: column.tabs.orderedIDs,
            kinds: store.kinds(inColumn: column)
        )
        let kindsInColumn = tabPairs.map(\.1)
        let selected: PanelKind? = {
            let raw = store.selectedKind(inColumn: column)
            if layout.isAIFullscreen, raw == .ai {
                return kindsInColumn.first
            }
            return raw
        }()
        let isTargeted = targetedRegionColumnID == column.id
        return VStack(spacing: 0) {
            bottomChromeBar(
                kinds: kindsInColumn,
                columnID: column.id,
                availableWidth: availableWidth,
                instanceIDs: tabPairs.map(\.0)
            )
            panelBody(for: selected, panelWidth: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .dockDropHighlight(isTargeted)
        .onDrop(
            of: DockPanelDragPayload.readableTypes,
            delegate: DockPanelDropDelegate(
                target: .bottomRegion(columnID: column.id),
                store: store,
                isTargeted: Binding(
                    get: { targetedRegionColumnID == column.id },
                    set: { targeted in
                        targetedRegionColumnID = targeted ? column.id : (
                            targetedRegionColumnID == column.id ? nil : targetedRegionColumnID
                        )
                    }
                )
            )
        )
    }

    private func columnDivider(
        leftIndex: Int,
        columns: [PanelColumn],
        totalWidth: CGFloat
    ) -> some View {
        let ratios = effectiveColumnWidthRatios
        let left = ratios.indices.contains(leftIndex) ? ratios[leftIndex] : columns[leftIndex].widthRatio
        let right = ratios.indices.contains(leftIndex + 1)
            ? ratios[leftIndex + 1]
            : columns[leftIndex + 1].widthRatio
        let pairSum = left + right
        let minRatio = max(0.12, Double(WindowDockLayoutStore.minimumBottomColumnWidth / max(totalWidth, 1)))
        return DualPaneSplitDivider(
            splitRatio: Binding(
                get: {
                    let live = effectiveColumnWidthRatios
                    return live.indices.contains(leftIndex) ? live[leftIndex] : left
                },
                set: { newLeft in
                    let base = dragColumnWidthRatios ?? store.bottomColumns.map(\.widthRatio)
                    dragColumnWidthRatios = WindowDockLayoutStore.livePairWidthRatios(
                        base,
                        leftIndex: leftIndex,
                        leftRatio: newLeft
                    )
                }
            ),
            containerWidth: max(totalWidth, 1),
            minRatio: min(minRatio, pairSum / 2),
            maxRatio: max(pairSum - minRatio, pairSum / 2),
            onDragEnded: {
                if let live = dragColumnWidthRatios {
                    store.applyBottomColumnWidthRatios(live)
                }
                dragColumnWidthRatios = nil
            },
            onDoubleClickEqualize: {
                let equalized = WindowDockLayoutStore.livePairWidthRatios(
                    store.bottomColumns.map(\.widthRatio),
                    leftIndex: leftIndex,
                    leftRatio: pairSum / 2
                )
                store.applyBottomColumnWidthRatios(equalized)
                dragColumnWidthRatios = nil
            }
        )
        .frame(width: PanelResizeHandleMetrics.hitExtent)
    }

    private func bottomChromeBar(
        kinds: [PanelKind],
        columnID: DockColumnID?,
        availableWidth: CGFloat,
        instanceIDs: [PanelInstanceID]
    ) -> some View {
        let canSplit = BottomDockLayoutActions.canSplit(store, availableWidth: availableWidth)
        let showsHostControls =
            columnID == nil
            || columnID == store.focusedBottomColumn()?.id
            || store.focusedBottomColumnID == nil

        return HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(zip(instanceIDs, kinds).enumerated()), id: \.element.0) { index, pair in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.08))
                                .frame(width: 1)
                                .frame(maxHeight: .infinity)
                        }
                        bottomTabChip(
                            pair.1,
                            instanceID: pair.0,
                            columnID: columnID,
                            availableWidth: availableWidth
                        )
                    }
                }
            }

            // 分栏时只在焦点列显示布局控件，避免多列重复。
            if showsHostControls {
                bottomLayoutToggleButton(canSplit: canSplit, availableWidth: availableWidth)

                BottomDockHostMenuButton(
                    canSplit: canSplit,
                    isColumns: isColumns,
                    onMoveToTrailing: {
                        if let selectedID = selectedInstanceID(inColumn: columnID) {
                            _ = store.moveInstance(selectedID, to: .trailing, before: nil)
                        }
                    },
                    onNewBottomPanel: { layout.addOutputPanel(in: .bottom) }, // show/focus terminal
                    onSplit: { _ = BottomDockLayoutActions.split(store, availableWidth: availableWidth) },
                    onMerge: { _ = BottomDockLayoutActions.merge(store) }
                )
                .frame(
                    width: OutputPanelMetrics.titleBarIconWidth,
                    height: OutputPanelMetrics.titleBarHeight
                )
                .fixedSize()
                .help(L10n.Dock.Bottom.layoutMenu)
            }
        }
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .background(DockTabChromeStyle.barBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DockTabChromeStyle.barSeparator)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    /// 标题栏直接露出双栏入口，不藏在 ⋯ 里。
    private func bottomLayoutToggleButton(
        canSplit: Bool,
        availableWidth: CGFloat
    ) -> some View {
        let enabled = isColumns || canSplit
        return Button {
            if isColumns {
                _ = BottomDockLayoutActions.merge(store)
            } else {
                _ = BottomDockLayoutActions.split(store, availableWidth: availableWidth)
            }
        } label: {
            // 2x1 = 左右分栏；1x2 是上下，勿混用。
            Image(systemName: isColumns ? "rectangle" : "rectangle.split.2x1")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.45))
                .frame(
                    width: OutputPanelMetrics.titleBarIconWidth,
                    height: OutputPanelMetrics.titleBarHeight
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(
            isColumns
                ? L10n.Dock.Bottom.mergeTabs
                : (canSplit ? L10n.Dock.Bottom.splitColumns : L10n.Dock.Bottom.splitNeedTwoTabs)
        )
        .instantHoverTooltip(
            isColumns
                ? L10n.Dock.Bottom.mergeTabs
                : (canSplit ? L10n.Dock.Bottom.splitColumns : L10n.Dock.Bottom.splitNeedTwoTabs)
        )
    }

    private func selectedInstanceID(inColumn columnID: DockColumnID?) -> PanelInstanceID? {
        if let columnID, let column = store.bottomColumns.first(where: { $0.id == columnID }) {
            return column.tabs.selectedID ?? column.tabs.orderedIDs.first
        }
        return store.document.bottom.tabs?.selectedID ?? store.bottomOrderedIDs.first
    }

    private func bottomTabChip(
        _ kind: PanelKind,
        instanceID: PanelInstanceID,
        columnID: DockColumnID?,
        availableWidth: CGFloat
    ) -> some View {
        let selectedID: PanelInstanceID? = {
            if let columnID, let column = store.bottomColumns.first(where: { $0.id == columnID }) {
                return column.tabs.selectedID
            }
            return store.document.bottom.tabs?.selectedID
        }()
        let canSplit = BottomDockLayoutActions.canSplit(store, availableWidth: availableWidth)

        let badge = kind == .ai
            ? jobStore.activeAIJobCount(ownerLayoutID: layout.layoutID)
            : 0
        return DockTabChip(
            title: kind.bottomTabTitle,
            isSelected: instanceID == selectedID,
            height: OutputPanelMetrics.titleBarHeight,
            isDropTargeted: targetedInstanceID == instanceID,
            badgeCount: badge,
            onSelect: { store.selectBottomInstance(instanceID, inColumn: columnID) },
            onClose: { store.closeInstance(instanceID) },
            onDrag: {
                DockPanelDragPayload(instanceID: instanceID, kind: kind).makeItemProvider()
            },
            dropDelegate: DockPanelDropDelegate(
                target: .bottomTab(columnID: columnID, before: instanceID),
                store: store,
                isTargeted: Binding(
                    get: { targetedInstanceID == instanceID },
                    set: { targeted in
                        targetedInstanceID = targeted ? instanceID : (
                            targetedInstanceID == instanceID ? nil : targetedInstanceID
                        )
                    }
                )
            )
        ) {
            Button(L10n.Dock.Move.toTrailing) {
                _ = store.moveInstance(instanceID, to: .trailing, before: nil)
            }
            Divider()
            if isColumns {
                Button(L10n.Dock.Bottom.moveToNewColumn) {
                    _ = BottomDockLayoutActions.splitSelecting(
                        store,
                        instanceID: instanceID,
                        columnID: columnID,
                        availableWidth: availableWidth
                    )
                }
                .disabled(!canSplit)
                Button(L10n.Dock.Bottom.mergeTabs) {
                    _ = BottomDockLayoutActions.merge(store)
                }
            } else {
                Button(L10n.Dock.Bottom.splitColumns) {
                    _ = BottomDockLayoutActions.splitSelecting(
                        store,
                        instanceID: instanceID,
                        columnID: columnID,
                        availableWidth: availableWidth
                    )
                }
                .disabled(!canSplit)
            }
            Divider()
            Button(L10n.Dock.Trailing.closeTab) {
                store.closeInstance(instanceID)
            }
        }
    }

    @ViewBuilder
    private func panelBody(for selected: PanelKind?, panelWidth: CGFloat) -> some View {
        let kind = selected ?? .output
        DockEmbeddedPanel(
            kind: kind,
            layout: layout,
            chrome: chrome,
            gitStatusStore: gitStatusStore,
            hostWindowID: hostWindowID,
            paneID: paneID,
            selection: $selection,
            items: items,
            cwd: cwd,
            sortOrder: sortOrder,
            showHiddenFiles: showHiddenFiles,
            autoCalculateDirectorySizes: autoCalculateDirectorySizes,
            directoryMetadataOverlay: directoryMetadataOverlay,
            panelWidth: panelWidth,
            showPreview: kindVisibilityBinding(.preview),
            showSnippets: kindVisibilityBinding(.snippets),
            showGit: kindVisibilityBinding(.git),
            showAI: kindVisibilityBinding(.ai),
            chromeDensity: .hostEmbedded,
            showsGitTopSeparator: false,
            outputExecutionContext: executionContext,
            onNavigate: onNavigateToDirectory,
            onOpenItem: onOpenItem,
            onOpenTerminalAtPath: onOpenTerminalAtPath,
            onRevealGitPath: onRevealGitPath
        )
    }

    /// 底部宿主内关闭 = 关掉该 kind（不论在底/右）；打开态以实例是否存在为准。
    private func kindVisibilityBinding(_ kind: PanelKind) -> Binding<Bool> {
        Binding(
            get: { store.document.hasKind(kind) },
            set: { visible in
                if !visible {
                    store.closeKind(kind)
                }
            }
        )
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
