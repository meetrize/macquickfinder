import FileList
import SwiftUI

/// 右/底宿主共用的面板内容工厂，避免 `panelContent` / `panelBody` 双份维护。
struct DockEmbeddedPanel: View {
    let kind: PanelKind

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
    let panelWidth: CGFloat

    @Binding var showPreview: Bool
    @Binding var showSnippets: Bool
    @Binding var showGit: Bool
    @Binding var showAI: Bool

    /// 标签/分栏宿主用 `.hostEmbedded`；右侧 stack 用 `.full`。
    var chromeDensity: DockPanelChromeDensity = .full
    var showsGitTopSeparator: Bool = false

    var outputExecutionContext: OutputExecutionContext
    var onNavigate: (String) -> Void
    var onOpenItem: (FileItem) -> Void
    var onOpenTerminalAtPath: (String) -> Void
    var onRevealGitPath: (String) -> Void

    var body: some View {
        panelBody
            .background {
                // 堆叠态：统一白底，避免 Preview/Snippets 等透出窗口灰底。
                if chromeDensity == .full {
                    Color(nsColor: .textBackgroundColor)
                }
            }
    }

    @ViewBuilder
    private var panelBody: some View {
        switch kind {
        case .preview:
            FilePreviewView(
                hostWindowID: hostWindowID,
                paneID: paneID,
                showPreview: $showPreview,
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
                showsCollapseAndClose: chromeDensity.showsCollapseAndClose
            )
        case .snippets:
            SnippetsPanelView(
                showSnippets: $showSnippets,
                chrome: chrome,
                selection: selection,
                items: items,
                cwd: cwd,
                showHiddenFiles: showHiddenFiles,
                panelWidth: max(panelWidth, 1),
                showsCollapseAndClose: chromeDensity.showsCollapseAndClose,
                showsKindTitle: chromeDensity.showsKindTitle
            )
        case .git:
            GitPanelView(
                showGit: $showGit,
                chrome: chrome,
                gitStatusStore: gitStatusStore,
                selection: selection,
                items: items,
                cwd: cwd,
                showsTopSeparator: showsGitTopSeparator,
                showsCollapseAndClose: chromeDensity.showsCollapseAndClose,
                showsKindTitle: chromeDensity.showsKindTitle,
                onRevealPath: onRevealGitPath
            )
        case .output:
            OutputPanelView(
                layout: layout,
                containerHeight: 800,
                maxPanelHeight: 800,
                embedStyle: .fillContainer,
                executionContext: outputExecutionContext,
                onNavigateToDirectory: onNavigate,
                showsDockMoveActions: false,
                showsJobTabBar: false
            )
        case .ai:
            // 全屏宿主在 ContentView；此处占位避免双实例抢滚动/状态。
            if layout.isAIFullscreen {
                Color(nsColor: .textBackgroundColor)
            } else {
                AIPanelView(
                    showAI: $showAI,
                    chromeDensity: chromeDensity,
                    isContentCollapsed: $chrome.isAIContentCollapsed,
                    isFullscreen: layout.isAIFullscreenBinding,
                    cwd: cwd,
                    selectedPaths: items
                        .filter { selection.contains($0.id) && !$0.isParentDirectoryEntry }
                        .map(\.id),
                    ownerLayoutID: layout.layoutID
                )
            }
        }
    }
}
