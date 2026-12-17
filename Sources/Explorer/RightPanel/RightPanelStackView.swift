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
    /// 与 AI/Output 相邻拖拽：记录边界与区域高度，松手时写入 preferredSize。
    @State private var fixedBoundaryDrag: FixedBoundaryDrag?
    /// 本窗口会话内已提交的 AI/Output 高度，优先于 store，避免松手后读到旧值回弹。
    @State private var committedFixedHeights: [PanelKind: CGFloat] = [:]
    @State private var isDockDropTargeted = false

    private struct FixedBoundaryDrag {
        var boundaryIndex: Int
        var regionHeight: CGFloat
        var upperHeight: CGFloat
    }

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

    private var collapsedChromeHeight: CGFloat { PanelTopBarMetrics.collapsedChromeHeight }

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
            let packed = stackPanelHeights(
                kinds: kinds,
                totalHeight: totalHeight,
                effective: effective
            )
            let heights = packed.heights
            let packToBottom = packed.packToBottom

            VStack(spacing: 0) {
                if packToBottom {
                    Spacer(minLength: 0)
                }
                ForEach(Array(kinds.enumerated()), id: \.offset) { index, kind in
                    let height = heights[index]
                    panelContent(for: kind, fillsHeight: kinds.count == 1)
                        .frame(height: height)
                        .frame(maxWidth: .infinity)
                        .clipShape(Rectangle())

                    if index < kinds.count - 1 {
                        let upper = kinds[index]
                        let lower = kinds[index + 1]
                        // 任一侧折叠时仍保留细线，避免下方面板上缘「消失」。
                        if canResizeStackBoundary(upper: upper, lower: lower) {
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
                        } else {
                            stackStaticSeparator(height: dividerThickness)
                        }
                    }
                }
            }
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: packToBottom ? .bottom : .top
            )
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

    private struct StackHeightPack {
        var heights: [CGFloat]
        /// 全部折叠时贴底，避免右侧底部留空隙。
        var packToBottom: Bool
    }

    private func stackPanelHeights(
        kinds: [PanelKind],
        totalHeight: CGFloat,
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> StackHeightPack {
        guard !kinds.isEmpty else {
            return StackHeightPack(heights: [], packToBottom: false)
        }
        let dividerThickness = VerticalResizeDividerMetrics.visualHeight
        let dividerBudget = stackDividerBudget(kinds: kinds, dividerThickness: dividerThickness)
        let available = max(0, totalHeight - dividerBudget)

        if kinds.count == 1 {
            if isCollapsed(kinds[0]) {
                return StackHeightPack(
                    heights: [min(collapsedChromeHeight, available)],
                    packToBottom: true
                )
            }
            return StackHeightPack(heights: [available], packToBottom: false)
        }

        let fixedIndices = kinds.indices.filter { isFixedStackKind(kinds[$0]) }
        let flexIndices = kinds.indices.filter { !isFixedStackKind(kinds[$0]) }

        var heights = Array(repeating: CGFloat(0), count: kinds.count)

        // 固定段（AI / Output）：折叠只占标题栏；展开先占偏好高度。
        let minFlexReserve = flexIndices.reduce(CGFloat(0)) { $0 + minHeight(for: kinds[$1]) }
        let maxFixedBudget = max(0, available - minFlexReserve)

        var fixedSum: CGFloat = 0
        for i in fixedIndices {
            let preferred = preferredFixedHeight(
                for: kinds[i],
                totalHeight: totalHeight,
                maxAllowed: maxFixedBudget
            )
            heights[i] = preferred
            fixedSum += preferred
        }

        if flexIndices.isEmpty {
            var onlyFixed = heights
            if fixedSum <= 0 {
                let share = available / CGFloat(kinds.count)
                onlyFixed = Array(repeating: share, count: kinds.count)
            } else if abs(fixedSum - available) >= 0.5 {
                let scale = available / fixedSum
                onlyFixed = heights.map { $0 * scale }
            }
            onlyFixed = applyFixedBoundaryDrag(
                heights: onlyFixed,
                kinds: kinds,
                divider: dividerThickness
            )
            return finalizeStackHeights(
                onlyFixed,
                kinds: kinds,
                totalHeight: totalHeight,
                dividerThickness: dividerThickness
            )
        }

        if fixedSum > maxFixedBudget, fixedSum > 0 {
            let scale = maxFixedBudget / fixedSum
            for i in fixedIndices {
                heights[i] *= scale
            }
            fixedSum = maxFixedBudget
        }

        let flexBudget = max(0, available - fixedSum)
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

        let dragged = applyFixedBoundaryDrag(
            heights: heights,
            kinds: kinds,
            divider: dividerThickness
        )
        return finalizeStackHeights(
            dragged,
            kinds: kinds,
            totalHeight: totalHeight,
            dividerThickness: dividerThickness
        )
    }

    /// 剩余高度补给最后一个展开面板；若全部折叠则贴底。
    private func finalizeStackHeights(
        _ heights: [CGFloat],
        kinds: [PanelKind],
        totalHeight: CGFloat,
        dividerThickness: CGFloat
    ) -> StackHeightPack {
        var next = heights
        let used = next.reduce(CGFloat(0), +)
            + stackDividerBudget(kinds: kinds, dividerThickness: dividerThickness)
        let leftover = totalHeight - used
        let expandedIndices = kinds.indices.filter { !isCollapsed(kinds[$0]) }
        if leftover > 0.5, let lastExpanded = expandedIndices.last {
            next[lastExpanded] += leftover
            return StackHeightPack(heights: next, packToBottom: false)
        }
        return StackHeightPack(
            heights: next,
            packToBottom: expandedIndices.isEmpty && kinds.count >= 1
        )
    }

    private func stackDividerBudget(kinds: [PanelKind], dividerThickness: CGFloat) -> CGFloat {
        // 面板之间始终占一条分隔（可拖或静态细线），折叠后也不去掉上缘线。
        CGFloat(max(0, kinds.count - 1)) * dividerThickness
    }

    private func canResizeStackBoundary(upper: PanelKind, lower: PanelKind) -> Bool {
        !isCollapsed(upper) && !isCollapsed(lower)
    }

    private func stackStaticSeparator(height: CGFloat) -> some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: height)
            .frame(maxWidth: .infinity)
    }

    private func isCollapsed(_ kind: PanelKind) -> Bool {
        switch kind {
        case .preview: return chrome.isPreviewContentCollapsed
        case .snippets: return chrome.isSnippetsContentCollapsed
        case .git: return chrome.isGitContentCollapsed
        case .ai: return chrome.isAIContentCollapsed
        case .output: return false
        }
    }

    private func applyFixedBoundaryDrag(
        heights: [CGFloat],
        kinds: [PanelKind],
        divider: CGFloat
    ) -> [CGFloat] {
        guard let drag = fixedBoundaryDrag,
              kinds.indices.contains(drag.boundaryIndex),
              kinds.indices.contains(drag.boundaryIndex + 1)
        else {
            return heights
        }
        var next = heights
        let index = drag.boundaryIndex
        let region = drag.regionHeight
        let clampedUpper = min(
            max(drag.upperHeight, minHeight(for: kinds[index])),
            region - divider - minHeight(for: kinds[index + 1])
        )
        next[index] = clampedUpper
        next[index + 1] = max(minHeight(for: kinds[index + 1]), region - divider - clampedUpper)
        return next
    }

    private func preferredFixedHeight(
        for kind: PanelKind,
        totalHeight: CGFloat,
        maxAllowed: CGFloat = .greatestFiniteMagnitude
    ) -> CGFloat {
        if isCollapsed(kind) {
            return collapsedChromeHeight
        }
        let fallback = min(220, max(140, totalHeight * 0.35))
        let raw: CGFloat = {
            if let committed = committedFixedHeights[kind] {
                return committed
            }
            if let stored = chrome.dockStore.preferredHeightPoints(for: kind) {
                return CGFloat(stored)
            }
            return fallback
        }()
        let cappedMax = min(maxAllowed, max(fallback, totalHeight * 0.85))
        return min(max(raw, minHeight(for: kind)), cappedMax)
    }

    private func isFixedStackKind(_ kind: PanelKind) -> Bool {
        kind == .ai || kind == .output
    }

    private func minHeight(for kind: PanelKind) -> CGFloat {
        if isCollapsed(kind) {
            return collapsedChromeHeight
        }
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
        // 分隔条显示条件仍按「有分隔」的语义判断。
        let layoutInputForGates = heightInput(totalHeight: flexBudget, stackDividerHeight: dividerThickness)

        // Preview ↔ Snippets：拖拽区域必须是两面板+分隔条的真实高度。
        if Set([upper, lower]) == [.preview, .snippets],
           RightPanelHeightCalculator.shouldShowResizeDivider(for: layoutInputForGates) {
            let topIsPreview = upper == .preview
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: regionHeight,
                minTopHeight: topIsPreview ? previewMinHeight : snippetsMinHeight,
                minBottomHeight: topIsPreview ? snippetsMinHeight : previewMinHeight,
                onHeightChange: { newUpper in
                    // flex 计算器按「面板本体」分配；把区域高度换算成不含分隔条的上方面板高度。
                    dragPreviewHeight = topIsPreview
                        ? newUpper
                        : max(0, regionHeight - newUpper - dividerThickness)
                },
                onDragEnded: { finalUpper in
                    let usable = max(regionHeight - dividerThickness, 1)
                    let previewPortion = topIsPreview
                        ? finalUpper
                        : max(0, regionHeight - finalUpper - dividerThickness)
                    chrome.previewSnippetsSplitRatio = Double(previewPortion / usable)
                    dragPreviewHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else if Set([upper, lower]) == [.snippets, .git],
                  RightPanelHeightCalculator.shouldShowSnippetsGitDivider(for: layoutInputForGates) {
            let topIsSnippets = upper == .snippets
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: regionHeight,
                minTopHeight: topIsSnippets ? snippetsMinHeight : gitMinHeight,
                minBottomHeight: topIsSnippets ? gitMinHeight : snippetsMinHeight,
                onHeightChange: { newUpper in
                    dragSnippetsHeight = topIsSnippets
                        ? newUpper
                        : max(0, regionHeight - newUpper - dividerThickness)
                },
                onDragEnded: { finalUpper in
                    let newGitHeight = topIsSnippets
                        ? max(gitMinHeight, regionHeight - finalUpper - dividerThickness)
                        : finalUpper
                    chrome.setGitPanelHeight(newGitHeight)
                    dragSnippetsHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else if Set([upper, lower]) == [.preview, .git],
                  RightPanelHeightCalculator.shouldShowPreviewGitDivider(for: layoutInputForGates) {
            let topIsPreview = upper == .preview
            VerticalResizeDivider(
                previewHeight: upperHeight,
                totalHeight: regionHeight,
                minTopHeight: topIsPreview ? previewMinHeight : gitMinHeight,
                minBottomHeight: topIsPreview ? gitMinHeight : previewMinHeight,
                onHeightChange: { newUpper in
                    dragPreviewHeight = topIsPreview
                        ? newUpper
                        : max(0, regionHeight - newUpper - dividerThickness)
                },
                onDragEnded: { finalUpper in
                    let newGitHeight = topIsPreview
                        ? max(gitMinHeight, regionHeight - finalUpper - dividerThickness)
                        : finalUpper
                    chrome.setGitPanelHeight(newGitHeight)
                    dragPreviewHeight = nil
                }
            )
            .verticalResizeDividerChrome()
        } else if (isFixedStackKind(upper) || isFixedStackKind(lower)),
                  canResizeStackBoundary(upper: upper, lower: lower) {
            // 与 AI/Output 相邻：拖动调整固定段高度。
            let fixedKind = isFixedStackKind(lower) ? lower : upper
            let fixedIsLower = isFixedStackKind(lower)
            // 拖拽中用会话里锁定的 region，避免 SwiftUI 刷新捕获到变化中的 regionHeight。
            let sessionRegion = fixedBoundaryDrag?.boundaryIndex == boundaryIndex
                ? (fixedBoundaryDrag?.regionHeight ?? regionHeight)
                : regionHeight
            let sessionUpper = fixedBoundaryDrag?.boundaryIndex == boundaryIndex
                ? (fixedBoundaryDrag?.upperHeight ?? upperHeight)
                : upperHeight
            VerticalResizeDivider(
                previewHeight: sessionUpper,
                totalHeight: sessionRegion,
                minTopHeight: minHeight(for: upper),
                minBottomHeight: minHeight(for: lower),
                onHeightChange: { newUpper in
                    let lockedRegion = fixedBoundaryDrag?.boundaryIndex == boundaryIndex
                        ? (fixedBoundaryDrag?.regionHeight ?? regionHeight)
                        : regionHeight
                    fixedBoundaryDrag = FixedBoundaryDrag(
                        boundaryIndex: boundaryIndex,
                        regionHeight: lockedRegion,
                        upperHeight: newUpper
                    )
                },
                onDragEnded: { finalUpper in
                    let lockedRegion = fixedBoundaryDrag?.regionHeight ?? sessionRegion
                    let newFixed = fixedIsLower
                        ? max(minHeight(for: fixedKind), lockedRegion - finalUpper - dividerThickness)
                        : max(minHeight(for: fixedKind), finalUpper)
                    committedFixedHeights[fixedKind] = newFixed
                    chrome.dockStore.setPreferredHeightPoints(Double(newFixed), for: fixedKind)
                    fixedBoundaryDrag = nil
                }
            )
            .verticalResizeDividerChrome()
        } else {
            stackStaticSeparator(height: dividerThickness)
        }
    }

    /// 从总高度扣除 AI/Output 与可见分隔条后，留给 Preview/Snippets/Git 的预算。
    private func flexBudgetExcludingFixed(
        totalHeight: CGFloat,
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> CGFloat {
        let kinds = visibleStackKinds(effective: effective)
        let dividerThickness = VerticalResizeDividerMetrics.visualHeight
        let dividerBudget = stackDividerBudget(kinds: kinds, dividerThickness: dividerThickness)
        let available = max(0, totalHeight - dividerBudget)
        let flexIndices = kinds.indices.filter { !isFixedStackKind(kinds[$0]) }
        let minFlexReserve = flexIndices.reduce(CGFloat(0)) { $0 + minHeight(for: kinds[$1]) }
        let maxFixedBudget = max(0, available - minFlexReserve)
        let fixedSum = kinds
            .filter(isFixedStackKind)
            .reduce(CGFloat(0)) { partial, kind in
                partial + preferredFixedHeight(
                    for: kind,
                    totalHeight: totalHeight,
                    maxAllowed: maxFixedBudget
                )
            }
        return max(0, available - min(fixedSum, maxFixedBudget))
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
