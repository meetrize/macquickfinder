import SwiftUI

struct RightPanelStackView: View {
    @ObservedObject var chrome: ExplorerPaneChromeState
    @ObservedObject var layout: ExplorerWindowLayoutState
    let rightPanelMode: RightPanelMode
    @ObservedObject var gitStatusStore: GitStatusStore

    let hostWindowID: UUID
    let paneID: ExplorerPaneID
    @Binding var selection: Set<FileItem.ID>
    let items: [FileItem]
    /// 是否有真实选中（排除 `..` 虚拟项）；auto 模式无选中时整列隐藏。
    var hasSelection: Bool = true
    let cwd: String
    let sortOrder: SortOrder
    let showHiddenFiles: Bool
    let autoCalculateDirectorySizes: Bool
    let directoryMetadataOverlay: DirectoryMetadataOverlay
    let panelWidth: CGFloat
    let onNavigate: (String) -> Void
    let onOpenItem: (FileItem) -> Void
    let onOpenTerminalAtPath: (String) -> Void
    let onRevealGitPath: (String) -> Void

    @State private var dragPreviewHeight: CGFloat?
    @State private var dragSnippetsHeight: CGFloat?
    /// 与 AI/Output 相邻拖拽时：上方面板的临时高度（index → height）。
    @State private var dragFixedBoundaryUpperHeight: CGFloat?
    @State private var dragFixedBoundaryIndex: Int?
    @State private var isDockDropTargeted = false

    private var previewMinHeight: CGFloat {
        chrome.isPreviewContentCollapsed ? PanelTopBarMetrics.collapsedChromeHeight : 80
    }

    private var snippetsMinHeight: CGFloat {
        chrome.isSnippetsContentCollapsed ? PanelTopBarMetrics.collapsedChromeHeight : 80
    }

    private var gitMinHeight: CGFloat {
        chrome.isGitContentCollapsed ? PanelTopBarMetrics.collapsedChromeHeight : GitPanelMetrics.minHeight
    }

    private var aiMinHeight: CGFloat { 140 }
    private var outputMinHeight: CGFloat { 140 }

    var body: some View {
        let effective = chrome.effectiveRightPanelVisibility(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
        Group {
            if chrome.trailingHostMode == .tabs {
                tabsHost(effective: effective)
            } else {
                stackHost(effective: effective)
            }
        }
        .dockDropHighlight(isDockDropTargeted)
        .onDrop(
            of: DockPanelDragPayload.readableTypes,
            delegate: DockPanelDropDelegate(
                target: .trailingRegion,
                store: chrome.dockStore,
                isTargeted: $isDockDropTargeted
            )
        )
        .onChange(of: chrome.showPreview) { isVisible in
            if !isVisible {
                PreviewSessionStore.shared.removeInlineSessions(
                    forHostWindowID: hostWindowID,
                    paneID: paneID
                )
            }
        }
    }

    // MARK: - Tabs host (P1)

    @ViewBuilder
    private func tabsHost(
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> some View {
        let kinds = visibleStackKinds(effective: effective)
        let selected = chrome.selectedTrailingKind.flatMap { kind in
            kinds.contains(kind) ? kind : nil
        } ?? kinds.first

        VStack(spacing: 0) {
            if !kinds.isEmpty {
                RightPanelTabBar(chrome: chrome)
                    .frame(minWidth: 0, maxWidth: .infinity)
            }
            if let selected {
                panelContent(for: selected, fillsHeight: true)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            if let selected {
                chrome.selectTrailingKind(selected)
            }
        }
        .onChange(of: selected) { newValue in
            if let newValue, chrome.selectedTrailingKind != newValue {
                chrome.selectTrailingKind(newValue)
            }
        }
    }

    // MARK: - Stack host

    /// 按标签顺序堆叠：左侧标签在上、右侧在下；AI/Output 先预留高度，避免被 Preview 吃满裁切。
    private func stackHost(
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> some View {
        GeometryReader { geo in
            let totalHeight = geo.size.height
            let kinds = visibleStackKinds(effective: effective)
            let dividerThickness = VerticalResizeDividerMetrics.visualHeight
            let heights = stackPanelHeights(
                kinds: kinds,
                totalHeight: totalHeight,
                effective: effective
            )

            VStack(spacing: 0) {
                ForEach(Array(kinds.enumerated()), id: \.offset) { index, kind in
                    let height = heights[index]
                    panelContent(for: kind, fillsHeight: kinds.count == 1)
                        .frame(height: height)
                        .frame(maxWidth: .infinity)
                        .clipShape(Rectangle())

                    if index < kinds.count - 1 {
                        let upper = kinds[index]
                        let lower = kinds[index + 1]
                        let upperHeight = heights[index]
                        let regionHeight = upperHeight + dividerThickness + heights[index + 1]
                        stackBoundaryDivider(
                            upper: upper,
                            lower: lower,
                            upperHeight: upperHeight,
                            regionHeight: regionHeight,
                            effective: effective,
                            totalHeight: totalHeight,
                            boundaryIndex: index
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .animation(nil, value: heights)
        }
    }

    /// 与标签栏相同的可见顺序（`trailingOrderedKinds`）。
    private func visibleStackKinds(
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> [PanelKind] {
        chrome.trailingOrderedKinds.filter { kind in
            switch kind {
            case .preview: return effective.showPreview
            case .snippets: return effective.showSnippets
            case .git: return effective.showGit
            case .output, .ai: return true
            }
        }
    }

    private func stackPanelHeights(
        kinds: [PanelKind],
        totalHeight: CGFloat,
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> [CGFloat] {
        guard !kinds.isEmpty else { return [] }
        let dividerThickness = VerticalResizeDividerMetrics.visualHeight
        // 所有分隔条由外层 ForEach 绘制；flex 计算器使用 dividerHeight=0，避免重复计入。
        let dividerBudget = CGFloat(max(0, kinds.count - 1)) * dividerThickness
        let available = max(0, totalHeight - dividerBudget)

        if kinds.count == 1 {
            return [available]
        }

        let fixedIndices = kinds.indices.filter { isFixedStackKind(kinds[$0]) }
        let flexIndices = kinds.indices.filter { !isFixedStackKind(kinds[$0]) }

        var heights = Array(repeating: CGFloat(0), count: kinds.count)

        // 固定段（AI / Output）：先占偏好高度，保证不会被 Preview 等 flex 段挤出视口。
        var fixedSum: CGFloat = 0
        for i in fixedIndices {
            let preferred = preferredFixedHeight(for: kinds[i], totalHeight: totalHeight)
            heights[i] = preferred
            fixedSum += preferred
        }

        if flexIndices.isEmpty {
            if fixedSum <= 0 {
                let share = available / CGFloat(kinds.count)
                return Array(repeating: share, count: kinds.count)
            }
            if abs(fixedSum - available) < 0.5 {
                return applyFixedBoundaryDrag(heights: heights, kinds: kinds, divider: dividerThickness)
            }
            let scale = available / fixedSum
            return applyFixedBoundaryDrag(
                heights: heights.map { $0 * scale },
                kinds: kinds,
                divider: dividerThickness
            )
        }

        var scaledFixedSum = fixedSum
        if fixedSum > available * 0.55, fixedSum > 0 {
            let cap = available * 0.45
            let scale = cap / fixedSum
            for i in fixedIndices {
                heights[i] *= scale
            }
            scaledFixedSum = cap
        }

        let flexBudget = max(0, available - scaledFixedSum)
        // dividerHeight=0：分隔已在 dividerBudget 扣除，计算器只分配面板本体高度。
        let layoutInput = heightInput(totalHeight: flexBudget, stackDividerHeight: 0)
        let stableLayoutInput = heightInput(
            totalHeight: flexBudget,
            dragPreviewHeight: nil,
            stackDividerHeight: 0
        )
        let showPreviewGitDivider = RightPanelHeightCalculator.shouldShowPreviewGitDivider(for: layoutInput)
        let calculatedPreview = RightPanelHeightCalculator.previewHeight(for: layoutInput)
        let calculatedSnippets = RightPanelHeightCalculator.snippetsHeight(for: layoutInput)
        let calculatedGit = RightPanelHeightCalculator.gitHeight(for: layoutInput)
        let stablePreview = RightPanelHeightCalculator.previewHeight(for: stableLayoutInput)
        let stableLower = RightPanelHeightCalculator.lowerStackHeight(for: stableLayoutInput)
        let previewGitRegion = showPreviewGitDivider
            ? flexBudget
            : RightPanelHeightCalculator.previewGitRegionHeight(for: stableLayoutInput)

        let effectivePreview: CGFloat = {
            if let dragPreviewHeight { return min(dragPreviewHeight, flexBudget) }
            if dragSnippetsHeight != nil { return stablePreview }
            return calculatedPreview
        }()
        let effectiveSnippets: CGFloat = {
            if let dragSnippetsHeight { return dragSnippetsHeight }
            return calculatedSnippets
        }()
        let effectiveGit: CGFloat = {
            if let dragSnippetsHeight {
                return max(gitMinHeight, stableLower - dragSnippetsHeight)
            }
            if let dragPreviewHeight, showPreviewGitDivider {
                return max(gitMinHeight, previewGitRegion - dragPreviewHeight)
            }
            return calculatedGit
        }()

        for i in flexIndices {
            switch kinds[i] {
            case .preview: heights[i] = effectivePreview
            case .snippets: heights[i] = effectiveSnippets
            case .git: heights[i] = effectiveGit
            default: break
            }
        }

        return applyFixedBoundaryDrag(heights: heights, kinds: kinds, divider: dividerThickness)
    }

    private func applyFixedBoundaryDrag(
        heights: [CGFloat],
        kinds: [PanelKind],
        divider: CGFloat
    ) -> [CGFloat] {
        guard let index = dragFixedBoundaryIndex,
              let upperH = dragFixedBoundaryUpperHeight,
              kinds.indices.contains(index),
              kinds.indices.contains(index + 1)
        else {
            return heights
        }
        var next = heights
        let region = heights[index] + divider + heights[index + 1]
        let clampedUpper = min(
            max(upperH, minHeight(for: kinds[index])),
            region - divider - minHeight(for: kinds[index + 1])
        )
        next[index] = clampedUpper
        next[index + 1] = max(minHeight(for: kinds[index + 1]), region - divider - clampedUpper)
        return next
    }

    private func preferredFixedHeight(for kind: PanelKind, totalHeight: CGFloat) -> CGFloat {
        let fallback = min(220, max(140, totalHeight * 0.35))
        if let stored = chrome.dockStore.preferredHeightPoints(for: kind) {
            return min(max(CGFloat(stored), minHeight(for: kind)), max(fallback, totalHeight * 0.6))
        }
        return fallback
    }

    private func isFixedStackKind(_ kind: PanelKind) -> Bool {
        kind == .ai || kind == .output
    }

    private func minHeight(for kind: PanelKind) -> CGFloat {
        switch kind {
        case .preview: return previewMinHeight
        case .snippets: return snippetsMinHeight
        case .git: return gitMinHeight
        case .ai: return aiMinHeight
        case .output: return outputMinHeight
        }
    }

    @ViewBuilder
    private func stackBoundaryDivider(
        upper: PanelKind,
        lower: PanelKind,
        upperHeight: CGFloat,
        regionHeight: CGFloat,
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool),
        totalHeight: CGFloat,
        boundaryIndex: Int
    ) -> some View {
        let dividerThickness = VerticalResizeDividerMetrics.visualHeight
        let flexBudget = flexBudgetExcludingFixed(totalHeight: totalHeight, effective: effective)
        // 分隔条显示条件仍按「有分隔」的语义判断；高度分配本身用 dividerHeight=0。
        let layoutInputForGates = heightInput(totalHeight: flexBudget, stackDividerHeight: dividerThickness)
        let layoutInput = heightInput(totalHeight: flexBudget, stackDividerHeight: 0)
        let stableLayoutInput = heightInput(
            totalHeight: flexBudget,
            dragPreviewHeight: nil,
            stackDividerHeight: 0
        )

        // Preview ↔ Snippets（经典分隔）
        if Set([upper, lower]) == [.preview, .snippets],
           RightPanelHeightCalculator.shouldShowResizeDivider(for: layoutInputForGates) {
            let topIsPreview = upper == .preview
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: RightPanelHeightCalculator.upperSectionHeight(for: layoutInput),
                minTopHeight: topIsPreview ? previewMinHeight : snippetsMinHeight,
                minBottomHeight: topIsPreview ? snippetsMinHeight : previewMinHeight,
                onHeightChange: { dragPreviewHeight = $0 },
                onDragEnded: { finalHeight in
                    let upperSection = RightPanelHeightCalculator.upperSectionHeight(for: layoutInput)
                    guard upperSection > 0 else {
                        dragPreviewHeight = nil
                        return
                    }
                    let previewPortion = topIsPreview ? finalHeight : max(0, upperSection - finalHeight)
                    chrome.previewSnippetsSplitRatio = Double(previewPortion / upperSection)
                    dragPreviewHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else if Set([upper, lower]) == [.snippets, .git],
                  RightPanelHeightCalculator.shouldShowSnippetsGitDivider(for: layoutInputForGates) {
            let topIsSnippets = upper == .snippets
            let snippetsGitSplitRegionHeight = max(
                RightPanelHeightCalculator.snippetsGitSplitRegionHeight(for: stableLayoutInput),
                regionHeight
            )
            let stableLowerStackHeight = RightPanelHeightCalculator.lowerStackHeight(for: stableLayoutInput)
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: snippetsGitSplitRegionHeight,
                minTopHeight: topIsSnippets ? snippetsMinHeight : gitMinHeight,
                minBottomHeight: topIsSnippets ? gitMinHeight : snippetsMinHeight,
                onHeightChange: { dragSnippetsHeight = $0 },
                onDragEnded: { finalTopHeight in
                    let newGitHeight = topIsSnippets
                        ? stableLowerStackHeight - finalTopHeight
                        : finalTopHeight
                    chrome.setGitPanelHeight(newGitHeight)
                    dragSnippetsHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else if Set([upper, lower]) == [.preview, .git],
                  RightPanelHeightCalculator.shouldShowPreviewGitDivider(for: layoutInputForGates) {
            let topIsPreview = upper == .preview
            let previewGitRegionHeight = max(
                RightPanelHeightCalculator.previewGitRegionHeight(for: stableLayoutInput),
                regionHeight
            )
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: previewGitRegionHeight,
                minTopHeight: topIsPreview ? previewMinHeight : gitMinHeight,
                minBottomHeight: topIsPreview ? gitMinHeight : previewMinHeight,
                onHeightChange: { dragPreviewHeight = $0 },
                onDragEnded: { finalTopHeight in
                    let newGitHeight = topIsPreview
                        ? previewGitRegionHeight - finalTopHeight
                        : finalTopHeight
                    chrome.setGitPanelHeight(newGitHeight)
                    dragPreviewHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else if isFixedStackKind(upper) || isFixedStackKind(lower) {
            // 与 AI/Output 相邻：拖动调整固定段高度。
            let fixedKind = isFixedStackKind(lower) ? lower : upper
            let fixedIsLower = isFixedStackKind(lower)
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: regionHeight,
                minTopHeight: minHeight(for: upper),
                minBottomHeight: minHeight(for: lower),
                onHeightChange: { newUpper in
                    dragFixedBoundaryIndex = boundaryIndex
                    dragFixedBoundaryUpperHeight = newUpper
                },
                onDragEnded: { finalUpper in
                    let newFixed = fixedIsLower
                        ? max(minHeight(for: fixedKind), regionHeight - finalUpper - dividerThickness)
                        : finalUpper
                    chrome.dockStore.setPreferredHeightPoints(Double(newFixed), for: fixedKind)
                    dragFixedBoundaryIndex = nil
                    dragFixedBoundaryUpperHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: dividerThickness)
        }
    }

    /// 从总高度扣除 AI/Output 与全部分隔条后，留给 Preview/Snippets/Git 的预算。
    private func flexBudgetExcludingFixed(
        totalHeight: CGFloat,
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> CGFloat {
        let kinds = visibleStackKinds(effective: effective)
        let dividerThickness = VerticalResizeDividerMetrics.visualHeight
        let dividerBudget = CGFloat(max(0, kinds.count - 1)) * dividerThickness
        let available = max(0, totalHeight - dividerBudget)
        let fixedSum = kinds
            .filter(isFixedStackKind)
            .reduce(CGFloat(0)) { partial, kind in
                partial + preferredFixedHeight(for: kind, totalHeight: totalHeight)
            }
        var scaled = fixedSum
        if fixedSum > available * 0.55, fixedSum > 0 {
            scaled = available * 0.45
        }
        return max(0, available - scaled)
    }

    /// 右侧 tabs / 底部 tabs 已有标签关闭，栈叠模式才保留面板内折叠与关闭。
    private var showsPanelCollapseAndClose: Bool {
        chrome.trailingHostMode != .tabs
    }

    @ViewBuilder
    private func panelContent(for kind: PanelKind, fillsHeight: Bool) -> some View {
        let effective = chrome.effectiveRightPanelVisibility(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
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
            showPreview: $chrome.showPreview,
            showSnippets: $chrome.showSnippets,
            showGit: $chrome.showGit,
            showAI: Binding(
                get: { chrome.dockStore.document.hasKind(.ai) },
                set: { visible in
                    if !visible { chrome.dockStore.closeKind(.ai) }
                }
            ),
            chromeDensity: showsPanelCollapseAndClose ? .full : .hostEmbedded,
            showsGitTopSeparator: fillsHeight
                ? false
                : (!effective.showPreview && !effective.showSnippets),
            outputExecutionContext: OutputExecutionContext(
                cwd: cwd,
                selectedItems: FileItem.resolveSelection(ids: selection, from: items),
                showHiddenFiles: showHiddenFiles
            ),
            onNavigate: onNavigate,
            onOpenItem: onOpenItem,
            onOpenTerminalAtPath: onOpenTerminalAtPath,
            onRevealGitPath: onRevealGitPath
        )
    }

    private func heightInput(
        totalHeight: CGFloat,
        dragPreviewHeight: CGFloat? = nil,
        stackDividerHeight: CGFloat = VerticalResizeDividerMetrics.visualHeight
    ) -> RightPanelHeightCalculator.Input {
        let effective = chrome.effectiveRightPanelVisibility(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
        return RightPanelHeightCalculator.Input(
            totalHeight: totalHeight,
            showPreview: effective.showPreview,
            showSnippets: effective.showSnippets,
            showGit: effective.showGit,
            isPreviewContentCollapsed: chrome.isPreviewContentCollapsed,
            isSnippetsContentCollapsed: chrome.isSnippetsContentCollapsed,
            isGitContentCollapsed: chrome.isGitContentCollapsed,
            previewSnippetsSplitRatio: chrome.previewSnippetsSplitRatio,
            gitPanelHeight: chrome.gitPanelHeightValue,
            dragPreviewHeight: dragPreviewHeight ?? self.dragPreviewHeight,
            dividerHeight: stackDividerHeight,
            previewMinHeight: previewMinHeight,
            snippetsMinHeight: snippetsMinHeight,
            gitMinHeight: gitMinHeight,
            collapsedTitleBarHeight: PanelTopBarMetrics.collapsedChromeHeight
        )
    }
}

enum PanelTopBarMetrics {
    static let contentHeight: CGFloat = 28
    static let verticalPadding: CGFloat = 6
    static let chromeDividerHeight: CGFloat = 1
    static var totalHeight: CGFloat { contentHeight + verticalPadding * 2 }
    /// 折叠态：标题栏 + 下边缘 Divider，避免被 clip 裁掉。
    static var collapsedChromeHeight: CGFloat { totalHeight + chromeDividerHeight }
}

enum OutputPanelMetrics {
    static let titleBarHeight: CGFloat = 26
    /// 满高矩形标签：与标题栏同高。
    static let titleBarChipHeight: CGFloat = titleBarHeight
    static let titleBarIconWidth: CGFloat = 22
}
