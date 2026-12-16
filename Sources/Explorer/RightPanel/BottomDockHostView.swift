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

    @State private var targetedInstanceID: PanelInstanceID?
    @State private var targetedRegionColumnID: DockColumnID?
    @State private var isHostRegionTargeted = false

    private var store: WindowDockLayoutStore { layout.dockStore }
    private var kinds: [PanelKind] { store.bottomOrderedKinds }
    private var isColumns: Bool { store.bottomHostMode == .columns }

    var body: some View {
        Group {
            if !layout.isOutputPanelVisible || kinds.isEmpty {
                EmptyView()
            } else if !isColumns, !kinds.isEmpty, kinds.allSatisfy({ $0 == .output }) {
                // 底部仅有终端时：单一 chrome，不再套宿主标签 + Job 标签。
                OutputPanelView(
                    layout: layout,
                    containerHeight: containerHeight,
                    maxPanelHeight: maxPanelHeight,
                    embedStyle: .windowBottom,
                    executionContext: executionContext,
                    onNavigateToDirectory: onNavigateToDirectory,
                    // 搬家走标签右键「移到右侧」，不再显示 ⋯ 按钮。
                    showsDockMoveActions: false,
                    showsJobTabBar: false
                )
                .dockDropHighlight(isHostRegionTargeted)
                .onDrop(
                    of: DockPanelDragPayload.readableTypes,
                    delegate: DockPanelDropDelegate(
                        target: .bottomRegion(columnID: nil),
                        store: store,
                        isTargeted: $isHostRegionTargeted
                    )
                )
                .onAppear {
                    store.ensureSingleOutputInstance()
                }
            } else {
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
                        OutputPanelResizeHandle(
                            panelHeight: CGFloat(layout.outputPanelHeight),
                            minHeight: OutputPanelMetrics.minimumExpandedChromeHeight,
                            maxHeight: maxPanelHeight,
                            onHeightChange: { layout.outputPanelHeight = Double($0) },
                            onDragEnded: { layout.outputPanelHeight = Double($0) }
                        )
                        .frame(height: OutputPanelMetrics.resizeHandleHitHeight)
                        .offset(y: -OutputPanelMetrics.resizeHandleHitHeight / 2)
                        .zIndex(1)
                    }
                }
                .frame(height: bottomHostHeight)
            }
        }
    }

    private var bottomHostHeight: CGFloat {
        OutputPanelMetrics.clampedPanelHeight(
            desired: CGFloat(layout.outputPanelHeight),
            containerHeight: containerHeight,
            isContentCollapsed: layout.isOutputPanelContentCollapsed
        )
    }

    private func tabsBody(availableWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            bottomChromeBar(
                kinds: kinds,
                columnID: nil,
                availableWidth: availableWidth,
                instanceIDs: store.bottomOrderedIDs
            )
            panelBody(for: store.selectedBottomKind, panelWidth: availableWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
    }

    private func columnsBody(availableWidth: CGFloat) -> some View {
        let columns = store.bottomColumns
        let dividerCount = max(columns.count - 1, 0)
        let dividerWidth = PanelResizeHandleMetrics.hitExtent
        let dividerTotal = CGFloat(dividerCount) * dividerWidth
        let contentWidth = max(availableWidth - dividerTotal, 1)

        return HStack(spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                if index > 0 {
                    columnDivider(leftIndex: index - 1, columns: columns, totalWidth: contentWidth)
                }
                let width = max(
                    WindowDockLayoutStore.minimumBottomColumnWidth,
                    contentWidth * CGFloat(column.widthRatio)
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
        let kindsInColumn = store.kinds(inColumn: column)
        let selected = store.selectedKind(inColumn: column)
        let isTargeted = targetedRegionColumnID == column.id
        return VStack(spacing: 0) {
            bottomChromeBar(
                kinds: kindsInColumn,
                columnID: column.id,
                availableWidth: availableWidth,
                instanceIDs: column.tabs.orderedIDs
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
        let pairSum = columns[leftIndex].widthRatio + columns[leftIndex + 1].widthRatio
        let minRatio = max(0.12, Double(WindowDockLayoutStore.minimumBottomColumnWidth / max(totalWidth, 1)))
        return DualPaneSplitDivider(
            splitRatio: Binding(
                get: { store.bottomColumns[safe: leftIndex]?.widthRatio ?? columns[leftIndex].widthRatio },
                set: { store.setBottomColumnWidthRatio(leftIndex: leftIndex, leftRatio: $0) }
            ),
            containerWidth: max(totalWidth, 1),
            minRatio: min(minRatio, pairSum / 2),
            maxRatio: max(pairSum - minRatio, pairSum / 2),
            onDragEnded: nil,
            onDoubleClickEqualize: {
                store.setBottomColumnWidthRatio(leftIndex: leftIndex, leftRatio: pairSum / 2)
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
        let canSplit = store.canSplitBottom(availableWidth: availableWidth)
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
                    onNewBottomPanel: { layout.addOutputPanel(in: .bottom) },
                    onSplit: { _ = store.splitBottomColumn(availableWidth: availableWidth) },
                    onMerge: { _ = store.mergeBottomColumnsToTabs() }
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
        .background(Color(nsColor: .controlBackgroundColor))
    }

    /// 标题栏直接露出双栏入口，不藏在 ⋯ 里。
    private func bottomLayoutToggleButton(
        canSplit: Bool,
        availableWidth: CGFloat
    ) -> some View {
        let enabled = isColumns || canSplit
        return Button {
            if isColumns {
                _ = store.mergeBottomColumnsToTabs()
            } else {
                _ = store.splitBottomColumn(availableWidth: availableWidth)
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
        let isSelected = instanceID == selectedID
        let isTargeted = targetedInstanceID == instanceID
        let canSplit = store.canSplitBottom(availableWidth: availableWidth)

        return HStack(spacing: 4) {
            Text(kind.bottomTabTitle)
                .lineLimit(1)
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.secondary.opacity(0.85))
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
                .onTapGesture {
                    store.closeInstance(instanceID)
                }
        }
        .padding(.horizontal, 10)
        .frame(height: OutputPanelMetrics.titleBarHeight)
        .background(isSelected ? Color(nsColor: .windowBackgroundColor) : Color(nsColor: .controlBackgroundColor))
        .dockDropHighlight(isTargeted, cornerRadius: 0)
        .contentShape(Rectangle())
        .onTapGesture {
            store.selectBottomInstance(instanceID, inColumn: columnID)
        }
        .onDrag {
            DockPanelDragPayload(instanceID: instanceID, kind: kind).makeItemProvider()
        }
        .onDrop(
            of: DockPanelDragPayload.readableTypes,
            delegate: DockPanelDropDelegate(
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
        )
        .contextMenu {
            Button(L10n.Dock.Move.toTrailing) {
                _ = store.moveInstance(instanceID, to: .trailing, before: nil)
            }
            Divider()
            if isColumns {
                Button(L10n.Dock.Bottom.moveToNewColumn) {
                    store.selectBottomInstance(instanceID, inColumn: columnID)
                    _ = store.splitBottomColumn(availableWidth: availableWidth)
                }
                .disabled(!canSplit)
                Button(L10n.Dock.Bottom.mergeTabs) {
                    _ = store.mergeBottomColumnsToTabs()
                }
            } else {
                Button(L10n.Dock.Bottom.splitColumns) {
                    // 先选中该标签，拆分后它会进入右栏。
                    store.selectBottomInstance(instanceID, inColumn: columnID)
                    _ = store.splitBottomColumn(availableWidth: availableWidth)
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
        switch selected {
        case .output, .none:
            OutputPanelView(
                layout: layout,
                containerHeight: containerHeight,
                maxPanelHeight: maxPanelHeight,
                embedStyle: .fillContainer,
                executionContext: executionContext,
                onNavigateToDirectory: onNavigateToDirectory,
                showsDockMoveActions: false,
                showsJobTabBar: false
            )
        case .preview:
            FilePreviewView(
                hostWindowID: hostWindowID,
                paneID: paneID,
                showPreview: kindVisibilityBinding(.preview),
                chrome: chrome,
                selection: $selection,
                items: items,
                directoryPath: cwd,
                sortOrder: sortOrder,
                showHiddenFiles: showHiddenFiles,
                autoCalculateDirectorySizes: autoCalculateDirectorySizes,
                metadataOverlay: directoryMetadataOverlay,
                onNavigate: onNavigateToDirectory,
                onOpenItem: onOpenItem,
                onOpenTerminalAtPath: onOpenTerminalAtPath,
                // 底部标签已可关闭，不重复折叠/关闭。
                showsCollapseAndClose: false
            )
        case .snippets:
            SnippetsPanelView(
                showSnippets: kindVisibilityBinding(.snippets),
                chrome: chrome,
                selection: selection,
                items: items,
                cwd: cwd,
                showHiddenFiles: showHiddenFiles,
                panelWidth: max(panelWidth, 1),
                showsCollapseAndClose: false
            )
        case .git:
            GitPanelView(
                showGit: kindVisibilityBinding(.git),
                chrome: chrome,
                gitStatusStore: gitStatusStore,
                selection: selection,
                items: items,
                cwd: cwd,
                showsTopSeparator: false,
                showsCollapseAndClose: false,
                onRevealPath: onRevealGitPath
            )
        }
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
