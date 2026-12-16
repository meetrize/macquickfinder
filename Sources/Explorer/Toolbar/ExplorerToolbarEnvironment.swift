import FileList
import SwiftUI

struct ExplorerToolbarEnvironment {
    var layout: ExplorerWindowLayoutState
    /// 工具栏预览/片段/Git 勾选态与切换目标：当前活动栏 chrome。
    var activeChrome: ExplorerPaneChromeState
    var showHiddenFiles: Bool
    var sortOrder: SortOrder
    var autoCalculateDirectorySizes: Bool
    var useIconPreview: Bool
    var hoverPreviewEnabled: Bool
    var fileListViewMode: FileListViewMode
    var selectedItems: [FileItem]
    var deletableSelectedItems: [FileItem]
    var leftPanelMode: LeftPanelMode
    var isCustomizing: Bool
    var isOperationRecording: Bool

    var toggleLeftPanelVisibility: () -> Void
    var openNewWindow: () -> Void
    var createNewFolder: () -> Void
    var createNewFile: () -> Void
    var deleteSelectedItems: () -> Void
    var toggleHiddenFiles: () -> Void
    var setSortOrder: (SortOrder) -> Void
    var toggleAutoCalculateDirectorySizes: () -> Void
    var toggleUseIconPreview: () -> Void
    var toggleHoverPreview: () -> Void
    var performOpenApp: (CustomOpenAppAction) -> Void
    var editOpenApp: (CustomOpenAppAction) -> Void
    var performOpenShortcut: (CustomOpenShortcutAction) -> Void
    var toggleOperationRecording: () -> Void
    var toggleDualPane: () -> Void
    var toggleActiveRightPanel: () -> Void
    var toggleActivePreview: () -> Void
    var toggleActiveSnippets: () -> Void
    var toggleActiveGit: () -> Void

    func withCustomizing(_ value: Bool) -> ExplorerToolbarEnvironment {
        var copy = self
        copy.isCustomizing = value
        return copy
    }
}

enum ToolbarBuiltinDispatcher {
    @MainActor
    static func perform(_ id: ToolbarBuiltinID, environment: ExplorerToolbarEnvironment) {
        guard !environment.isCustomizing else { return }

        switch id {
        case .leftPanel:
            environment.toggleLeftPanelVisibility()
        case .rightPanel:
            environment.toggleActiveRightPanel()
        case .newWindow:
            environment.openNewWindow()
        case .preview:
            environment.toggleActivePreview()
        case .snippets:
            environment.toggleActiveSnippets()
        case .git:
            environment.toggleActiveGit()
        case .recordOperations:
            environment.toggleOperationRecording()
        case .outputPanel:
            environment.layout.toggleOutputPanel()
        case .aiPanel:
            environment.layout.toggleAIPanel()
        case .newFolder:
            environment.createNewFolder()
        case .newFile:
            environment.createNewFile()
        case .delete:
            environment.deleteSelectedItems()
        case .toggleHiddenFiles:
            environment.toggleHiddenFiles()
        case .listView:
            environment.layout.setFileListViewMode(.list)
        case .thumbnailView:
            environment.layout.setFileListViewMode(.thumbnail)
        case .dualPane:
            environment.toggleDualPane()
        case .thumbnailSizeSlider, .sortMenu, .browseSettingsMenu:
            break
        }
    }
}
