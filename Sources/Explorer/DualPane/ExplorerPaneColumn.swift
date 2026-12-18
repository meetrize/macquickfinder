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

    /// 拖拽宽度只活在本栏，避免写回 ContentView.@State 导致整窗（含文件列表）每帧重建。
    @State private var livePreviewPanelWidth: CGFloat

    init(
        paneID: ExplorerPaneID,
        chrome: ExplorerPaneChromeState,
        layout: ExplorerWindowLayoutState,
        rightPanelMode: RightPanelMode,
        gitStatusStore: GitStatusStore,
        hostWindowID: UUID,
        sessionStore: ExplorerWindowSessionStore,
        items: [FileItem],
        cwd: String,
        sortOrder: SortOrder,
        showHiddenFiles: Bool,
        autoCalculateDirectorySizes: Bool,
        directoryMetadataOverlay: DirectoryMetadataOverlay,
        listingToken: String,
        initialPreviewPanelWidth: CGFloat,
        minPreviewPanelWidth: CGFloat,
        minBrowserWidth: CGFloat,
        deferHeavyRightPanels: Bool,
        deferRightPanelForSelectionReveal: Bool,
        onPreviewWidthCommitted: @escaping (CGFloat) -> Void,
        onNavigate: @escaping (String) -> Void,
        onOpenItem: @escaping (FileItem) -> Void,
        onOpenTerminalAtPath: @escaping (String) -> Void,
        onRevealGitPath: @escaping (String) -> Void,
        @ViewBuilder browser: @escaping () -> Browser
    ) {
        self.paneID = paneID
        self.chrome = chrome
        self.layout = layout
        self.rightPanelMode = rightPanelMode
        self.gitStatusStore = gitStatusStore
        self.hostWindowID = hostWindowID
        self.sessionStore = sessionStore
        self.items = items
        self.cwd = cwd
        self.sortOrder = sortOrder
        self.showHiddenFiles = showHiddenFiles
        self.autoCalculateDirectorySizes = autoCalculateDirectorySizes
        self.directoryMetadataOverlay = directoryMetadataOverlay
        self.listingToken = listingToken
        self.minPreviewPanelWidth = minPreviewPanelWidth
        self.minBrowserWidth = minBrowserWidth
        self.deferHeavyRightPanels = deferHeavyRightPanels
        self.deferRightPanelForSelectionReveal = deferRightPanelForSelectionReveal
        self.onPreviewWidthCommitted = onPreviewWidthCommitted
        self.onNavigate = onNavigate
        self.onOpenItem = onOpenItem
        self.onOpenTerminalAtPath = onOpenTerminalAtPath
        self.onRevealGitPath = onRevealGitPath
        self.browser = browser
        _livePreviewPanelWidth = State(initialValue: initialPreviewPanelWidth)
    }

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
                // 从持久化宽度恢复；勿用默认 live(320) 回写，否则冷启动会冲掉上次宽度。
                restorePersistedWidth(maxPreview: maxPreview)
            }
            .onChange(of: chrome.previewPanelWidth) { stored in
                let restored = min(
                    max(CGFloat(stored), minPreviewPanelWidth),
                    maxPreview
                )
                if abs(livePreviewPanelWidth - restored) > 0.5 {
                    livePreviewPanelWidth = restored
                }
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
                // 窗口变窄导致被迫收缩时才写回；变宽不抬高已存宽度。
                let shouldCommit = next + 0.5 < livePreviewPanelWidth
                syncWidth(next, commit: shouldCommit)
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

    private func restorePersistedWidth(maxPreview: CGFloat) {
        let stored = CGFloat(chrome.previewPanelWidth)
        let restored = min(max(stored, minPreviewPanelWidth), maxPreview)
        if abs(livePreviewPanelWidth - restored) > 0.5 {
            livePreviewPanelWidth = restored
        }
        // 仅当当前窗口装不下上次宽度时，才把收窄后的值写回持久化。
        if restored + 0.5 < stored {
            onPreviewWidthCommitted(restored)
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
