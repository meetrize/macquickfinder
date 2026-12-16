import FileList
import SwiftUI

/// 单栏单元：浏览列 + 本栏独立右栏（预览 / 片段 / Git）。
struct ExplorerPaneColumn<Browser: View>: View {
    let paneID: ExplorerPaneID
    @ObservedObject var chrome: ExplorerPaneChromeState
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
            let maxPreview = max(
                minPreviewPanelWidth,
                available - minBrowserWidth
            )
            let clampedPreview = min(
                max(livePreviewPanelWidth, minPreviewPanelWidth),
                max(maxPreview, minPreviewPanelWidth)
            )

            HStack(spacing: 0) {
                browser()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                ExplorerRightPanelVisibilityLane(
                    sessionStore: sessionStore,
                    chrome: chrome,
                    rightPanelMode: rightPanelMode,
                    items: items
                ) { hasSelection in
                    if deferHeavyRightPanels || deferRightPanelForSelectionReveal {
                        Color.clear
                            .frame(width: clampedPreview)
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
                                maxPreviewWidth: maxPreview,
                                previewWidth: clampedPreview,
                                selection: selectionBinding,
                                hasSelection: hasSelection
                            )
                        }
                    }
                }
            }
            .animation(nil, value: livePreviewPanelWidth)
            .frame(width: available, height: geo.size.height)
            .onAppear {
                if clampedPreview != livePreviewPanelWidth {
                    livePreviewPanelWidth = clampedPreview
                }
            }
            .onChange(of: available) { newWidth in
                let nextMax = max(minPreviewPanelWidth, newWidth - minBrowserWidth)
                let next = min(
                    max(livePreviewPanelWidth, minPreviewPanelWidth),
                    max(nextMax, minPreviewPanelWidth)
                )
                if next != livePreviewPanelWidth {
                    livePreviewPanelWidth = next
                    onPreviewWidthCommitted(next)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func paneRightPanel(
        maxPreviewWidth: CGFloat,
        previewWidth: CGFloat,
        selection: Binding<Set<FileItem.ID>>,
        hasSelection: Bool
    ) -> some View {
        HorizontalResizeDivider(
            trailingWidth: $livePreviewPanelWidth,
            minTrailingWidth: minPreviewPanelWidth,
            maxTrailingWidth: maxPreviewWidth,
            onDragEnded: {
                onPreviewWidthCommitted(livePreviewPanelWidth)
            }
        )
        .horizontalResizeDividerChrome()

        RightPanelStackView(
            chrome: chrome,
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
        .frame(width: previewWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
