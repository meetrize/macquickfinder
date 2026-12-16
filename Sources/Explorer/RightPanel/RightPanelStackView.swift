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
        let kinds = chrome.trailingOrderedKinds.filter { kind in
            switch kind {
            case .preview: return effective.showPreview
            case .snippets: return effective.showSnippets
            case .git: return effective.showGit
            case .output: return true
            }
        }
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

    // MARK: - Stack host (existing)

    private func stackHost(
        effective: (showPreview: Bool, showSnippets: Bool, showGit: Bool)
    ) -> some View {
        // Stack 布局高度算法按 Preview→Snippets→Git 角色计算；视觉顺序固定。
        // trailingOrderedKinds 的自定义顺序仅影响 Tabs 模式。
        GeometryReader { geo in
            let totalHeight = geo.size.height
            let layoutInput = heightInput(totalHeight: totalHeight)
            let stableLayoutInput = heightInput(totalHeight: totalHeight, dragPreviewHeight: nil)
            let dividerThickness = VerticalResizeDividerMetrics.visualHeight
            let showPreviewSnippetsDivider = RightPanelHeightCalculator.shouldShowResizeDivider(for: layoutInput)
            let showSnippetsGitDivider = RightPanelHeightCalculator.shouldShowSnippetsGitDivider(for: layoutInput)
            let showPreviewGitDivider = RightPanelHeightCalculator.shouldShowPreviewGitDivider(for: layoutInput)

            let calculatedPreviewHeight = RightPanelHeightCalculator.previewHeight(for: layoutInput)
            let calculatedSnippetsHeight = RightPanelHeightCalculator.snippetsHeight(for: layoutInput)
            let calculatedGitHeight = RightPanelHeightCalculator.gitHeight(for: layoutInput)

            let stablePreviewHeight = RightPanelHeightCalculator.previewHeight(for: stableLayoutInput)
            let stableLowerStackHeight = RightPanelHeightCalculator.lowerStackHeight(for: stableLayoutInput)
            let snippetsGitSplitRegionHeight = RightPanelHeightCalculator.snippetsGitSplitRegionHeight(for: stableLayoutInput)
            let previewGitRegionHeight = showPreviewGitDivider
                ? totalHeight
                : RightPanelHeightCalculator.previewGitRegionHeight(for: stableLayoutInput)

            let effectivePreviewHeight: CGFloat = {
                if let dragPreviewHeight { return dragPreviewHeight }
                if dragSnippetsHeight != nil { return stablePreviewHeight }
                return calculatedPreviewHeight
            }()

            let effectiveSnippetsHeight: CGFloat = {
                if let dragSnippetsHeight { return dragSnippetsHeight }
                return calculatedSnippetsHeight
            }()

            let effectiveGitHeight: CGFloat = {
                if let dragSnippetsHeight {
                    return max(
                        gitMinHeight,
                        stableLowerStackHeight - dragSnippetsHeight - dividerThickness
                    )
                }
                if dragPreviewHeight != nil, showPreviewGitDivider {
                    return max(
                        gitMinHeight,
                        previewGitRegionHeight - dragPreviewHeight! - dividerThickness
                    )
                }
                return calculatedGitHeight
            }()
            let shouldConstrainSnippetsHeight = effective.showGit || effective.showPreview

            VStack(spacing: 0) {
                if effective.showPreview {
                    panelContent(for: .preview, fillsHeight: false)
                        .frame(height: effectivePreviewHeight)
                        .clipShape(Rectangle())
                }

                if showPreviewSnippetsDivider {
                    VerticalResizeDivider(
                        previewHeight: effectivePreviewHeight,
                        totalHeight: RightPanelHeightCalculator.upperSectionHeight(for: layoutInput),
                        minTopHeight: previewMinHeight,
                        minBottomHeight: snippetsMinHeight,
                        onHeightChange: { dragPreviewHeight = $0 },
                        onDragEnded: { finalHeight in
                            let upperHeight = RightPanelHeightCalculator.upperSectionHeight(for: layoutInput)
                            guard upperHeight > 0 else {
                                dragPreviewHeight = nil
                                return
                            }
                            chrome.previewSnippetsSplitRatio = Double(finalHeight / upperHeight)
                            dragPreviewHeight = nil
                        }
                    )
                    .verticalResizeDividerChrome()
                }

                if effective.showSnippets {
                    panelContent(for: .snippets, fillsHeight: false)
                        .frame(height: shouldConstrainSnippetsHeight ? effectiveSnippetsHeight : nil)
                        .frame(maxHeight: shouldConstrainSnippetsHeight ? effectiveSnippetsHeight : .infinity)
                        .clipShape(Rectangle())
                }

                if showSnippetsGitDivider {
                    VerticalResizeDivider(
                        previewHeight: effectiveSnippetsHeight,
                        totalHeight: snippetsGitSplitRegionHeight,
                        minTopHeight: snippetsMinHeight,
                        minBottomHeight: gitMinHeight,
                        onHeightChange: { dragSnippetsHeight = $0 },
                        onDragEnded: { finalSnippetsHeight in
                            let newGitHeight = stableLowerStackHeight
                                - finalSnippetsHeight
                                - dividerThickness
                            chrome.setGitPanelHeight(newGitHeight)
                            dragSnippetsHeight = nil
                        }
                    )
                    .verticalResizeDividerChrome()
                }

                if showPreviewGitDivider {
                    VerticalResizeDivider(
                        previewHeight: effectivePreviewHeight,
                        totalHeight: previewGitRegionHeight,
                        minTopHeight: previewMinHeight,
                        minBottomHeight: gitMinHeight,
                        onHeightChange: { dragPreviewHeight = $0 },
                        onDragEnded: { finalPreviewHeight in
                            let newGitHeight = previewGitRegionHeight
                                - finalPreviewHeight
                                - dividerThickness
                            chrome.setGitPanelHeight(newGitHeight)
                            dragPreviewHeight = nil
                        }
                    )
                    .verticalResizeDividerChrome()
                }

                if effective.showGit {
                    panelContent(for: .git, fillsHeight: false)
                        .frame(height: effectiveGitHeight)
                        .clipShape(Rectangle())
                }

                // Stack 模式若含 Output：底部固定条（高度算法不含 output）。
                if chrome.trailingOrderedKinds.contains(.output) {
                    panelContent(for: .output, fillsHeight: false)
                        .frame(height: min(220, max(140, totalHeight * 0.35)))
                        .clipShape(Rectangle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .animation(nil, value: effectivePreviewHeight)
            .animation(nil, value: effectiveSnippetsHeight)
            .animation(nil, value: effectiveGitHeight)
        }
    }

    /// 右侧 tabs / 底部 tabs 已有标签关闭，栈叠模式才保留面板内折叠与关闭。
    private var showsPanelCollapseAndClose: Bool {
        chrome.trailingHostMode != .tabs
    }

    @ViewBuilder
    private func panelContent(for kind: PanelKind, fillsHeight: Bool) -> some View {
        switch kind {
        case .preview:
            FilePreviewView(
                hostWindowID: hostWindowID,
                paneID: paneID,
                showPreview: $chrome.showPreview,
                chrome: chrome,
                selection: $selection,
                items: items,
                directoryPath: cwd,
                sortOrder: sortOrder,
                showHiddenFiles: showHiddenFiles,
                autoCalculateDirectorySizes: autoCalculateDirectorySizes,
                metadataOverlay: directoryMetadataOverlay,
                onNavigate: onNavigate,
                onOpenItem: onOpenItem,
                onOpenTerminalAtPath: onOpenTerminalAtPath,
                showsCollapseAndClose: showsPanelCollapseAndClose
            )
        case .snippets:
            SnippetsPanelView(
                showSnippets: $chrome.showSnippets,
                chrome: chrome,
                selection: selection,
                items: items,
                cwd: cwd,
                showHiddenFiles: showHiddenFiles,
                panelWidth: panelWidth,
                showsCollapseAndClose: showsPanelCollapseAndClose
            )
        case .git:
            let effective = chrome.effectiveRightPanelVisibility(
                hasSelection: hasSelection,
                rightPanelMode: rightPanelMode
            )
            GitPanelView(
                showGit: $chrome.showGit,
                chrome: chrome,
                gitStatusStore: gitStatusStore,
                selection: selection,
                items: items,
                cwd: cwd,
                showsTopSeparator: fillsHeight
                    ? false
                    : (!effective.showPreview && !effective.showSnippets),
                showsCollapseAndClose: showsPanelCollapseAndClose,
                onRevealPath: onRevealGitPath
            )
        case .output:
            // 右侧标签显示「终端」，内容直接铺满，不再套一层 Job/Shell 标签栏。
            OutputPanelView(
                layout: layout,
                containerHeight: 800,
                maxPanelHeight: 800,
                embedStyle: .fillContainer,
                executionContext: OutputExecutionContext(
                    cwd: cwd,
                    selectedItems: FileItem.resolveSelection(ids: selection, from: items),
                    showHiddenFiles: showHiddenFiles
                ),
                onNavigateToDirectory: onNavigate,
                showsDockMoveActions: false,
                showsJobTabBar: false
            )
        }
    }

    private func heightInput(
        totalHeight: CGFloat,
        dragPreviewHeight: CGFloat? = nil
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
            dividerHeight: VerticalResizeDividerMetrics.visualHeight,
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
