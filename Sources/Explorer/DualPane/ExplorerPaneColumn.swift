import FileList
import SwiftUI

/// 单栏单元：浏览列 + 本栏独立右栏（预览 / 片段 / Git / Output）。
struct ExplorerPaneColumn<Browser: View>: View {
    let paneID: ExplorerPaneID
    @ObservedObject var chrome: ExplorerPaneChromeState
    @ObservedObject var layout: ExplorerWindowLayoutState
    let rightPanelMode: RightPanelMode
    @ObservedObject var gitStatusStore: GitStatusStore

    let hostWindowID: UUID
    let sessionStore: ExplorerWindowSessionStore
    let items: [FileItem]
    let cwd: String
    let sortOrder: SortOrder
    let showHiddenFiles: Bool
    let autoCalculateDirectorySizes: Bool
    let directoryMetadataOverlay: DirectoryMetadataOverlay
    let listingToken: String

    @Binding var livePreviewPanelWidth: CGFloat
    let minPreviewPanelWidth: CGFloat
    let minBrowserWidth: CGFloat

    var deferHeavyRightPanels: Bool
    var deferRightPanelForSelectionReveal: Bool

    let onPreviewWidthCommitted: (CGFloat) -> Void
    let onNavigate: (String) -> Void
    let onOpenItem: (FileItem) -> Void
    let onOpenTerminalAtPath: (String) -> Void
    let onRevealGitPath: (String) -> Void

    @ViewBuilder var browser: () -> Browser

    var body: some View {
        GeometryReader { geo in
            let available = max(geo.size.width, 1)
            let dividerLayout = HorizontalResizeDividerMetrics.visualWidth
            // 浏览列保底 + 分割条 1pt，剩余才是右栏上限；显示宽与拖拽上限必须同一值。
            let maxPreview = max(
                minPreviewPanelWidth,
                available - minBrowserWidth - dividerLayout
            )
            let displayWidth = min(
                max(livePreviewPanelWidth, minPreviewPanelWidth),
                maxPreview
            )

            HStack(spacing: 0) {
                browser()
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                ExplorerRightPanelVisibilityLane(
                    sessionStore: sessionStore,
                    chrome: chrome,
                    rightPanelMode: rightPanelMode,
                    items: items
                ) { hasSelection in
                    HStack(spacing: 0) {
                        // 与左侧边栏相同的居中命中：布局 1pt，竖线在槽中心 = 两栏交界，无左侧空隙。
                        HorizontalResizeDivider(
                            trailingWidth: $livePreviewPanelWidth,
                            minTrailingWidth: minPreviewPanelWidth,
                            maxTrailingWidth: maxPreview,
                            hitAlignment: .centered,
                            onDragEnded: {
                                let committed = min(
                                    max(livePreviewPanelWidth, minPreviewPanelWidth),
                                    maxPreview
                                )
                                if livePreviewPanelWidth != committed {
                                    livePreviewPanelWidth = committed
                                }
                                onPreviewWidthCommitted(committed)
                            }
                        )
                        .horizontalResizeDividerChrome(hitAlignment: .centered)

                        Group {
                            if deferHeavyRightPanels || deferRightPanelForSelectionReveal {
                                Color.clear
                                    .frame(width: displayWidth)
                                    .frame(maxHeight: .infinity)
                            } else {
                                ExplorerPreviewSelectionLane(
                                    sessionStore: sessionStore,
                                    secondarySelectionStore: sessionStore,
                                    useSecondary: false,
                                    items: items,
                                    listingToken: listingToken,
                                    hostWindowID: hostWindowID
                                ) { selectionBinding in
                                    paneRightPanel(
                                        previewWidth: displayWidth,
                                        selection: selectionBinding,
                                        hasSelection: hasSelection
                                    )
                                }
                            }
                        }
                        .frame(width: displayWidth, alignment: .leading)
                        .clipped()
                    }
                }
            }
            .animation(nil, value: livePreviewPanelWidth)
            .frame(width: available, height: geo.size.height, alignment: .leading)
            .clipped()
            .onAppear {
                syncWidth(displayWidth, commit: true)
            }
            .onChange(of: available) { newWidth in
                let nextMax = max(
                    minPreviewPanelWidth,
                    newWidth - minBrowserWidth - dividerLayout
                )
                let next = min(
                    max(livePreviewPanelWidth, minPreviewPanelWidth),
                    nextMax
                )
                syncWidth(next, commit: true)
            }
            .onChange(of: maxPreview) { newMax in
                // 拖拽触顶后若窗口变窄，立刻把 live 拉回，避免线停住、面板仍按旧 live 变宽。
                let next = min(
                    max(livePreviewPanelWidth, minPreviewPanelWidth),
                    newMax
                )
                syncWidth(next, commit: livePreviewPanelWidth != next)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func syncWidth(_ width: CGFloat, commit: Bool) {
        if livePreviewPanelWidth != width {
            livePreviewPanelWidth = width
            if commit {
                onPreviewWidthCommitted(width)
            }
        }
    }

    @ViewBuilder
    private func paneRightPanel(
        previewWidth: CGFloat,
        selection: Binding<Set<FileItem.ID>>,
        hasSelection: Bool
    ) -> some View {
        RightPanelStackView(
            chrome: chrome,
            layout: layout,
            rightPanelMode: rightPanelMode,
            gitStatusStore: gitStatusStore,
            hostWindowID: hostWindowID,
            paneID: paneID,
            selection: selection,
            items: items,
            hasSelection: hasSelection,
            cwd: cwd,
            sortOrder: sortOrder,
            showHiddenFiles: showHiddenFiles,
            autoCalculateDirectorySizes: autoCalculateDirectorySizes,
            directoryMetadataOverlay: directoryMetadataOverlay,
            panelWidth: previewWidth,
            onNavigate: onNavigate,
            onOpenItem: onOpenItem,
            onOpenTerminalAtPath: onOpenTerminalAtPath,
            onRevealGitPath: onRevealGitPath
        )
        .frame(width: previewWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
    }
}
