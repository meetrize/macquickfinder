import AppKit
import SwiftUI

/// 缩略图网格 NSCollectionView 宿主。
///
/// 选中用 get/set 闭包而非 `@Binding`，避免点选写回 store 时走全量 listing `updateNSView`。
public struct FileListThumbnailHost: NSViewRepresentable {
    public let rows: [FileListRow]
    public let interaction: FileListTableInteraction
    public let selectionGet: () -> Set<String>
    public let selectionSet: (Set<String>) -> Void
    @ObservedObject public var preferencesStore: FileListPreferencesStore
    public let cellSize: CGFloat
    public var onCellSizeChange: ((CGFloat) -> Void)?
    public let onOpenRow: (FileListRowOpenIntent) -> Void
    public var onVisibleDirectoryPathsChanged: (([String]) -> Void)?
    public var directorySizeProvider: DirectorySizeColumnProvider?
    public var directoryItemCountProvider: DirectoryItemCountColumnProvider?
    public var preferWorkspaceIcons: Bool
    public var rowHoverHighlight: Bool
    public var onHoverRowChange: ((FileListRow?, NSView?) -> Void)?
    
    public init(
        rows: [FileListRow],
        interaction: FileListTableInteraction,
        selectionGet: @escaping () -> Set<String>,
        selectionSet: @escaping (Set<String>) -> Void,
        preferencesStore: FileListPreferencesStore,
        cellSize: CGFloat,
        onCellSizeChange: ((CGFloat) -> Void)? = nil,
        onOpenRow: @escaping (FileListRowOpenIntent) -> Void,
        onVisibleDirectoryPathsChanged: (([String]) -> Void)? = nil,
        directorySizeProvider: DirectorySizeColumnProvider? = nil,
        directoryItemCountProvider: DirectoryItemCountColumnProvider? = nil,
        preferWorkspaceIcons: Bool = false,
        rowHoverHighlight: Bool = false,
        onHoverRowChange: ((FileListRow?, NSView?) -> Void)? = nil
    ) {
        self.rows = rows
        self.interaction = interaction
        self.selectionGet = selectionGet
        self.selectionSet = selectionSet
        self.preferencesStore = preferencesStore
        self.cellSize = cellSize
        self.onCellSizeChange = onCellSizeChange
        self.onOpenRow = onOpenRow
        self.onVisibleDirectoryPathsChanged = onVisibleDirectoryPathsChanged
        self.directorySizeProvider = directorySizeProvider
        self.directoryItemCountProvider = directoryItemCountProvider
        self.preferWorkspaceIcons = preferWorkspaceIcons
        self.rowHoverHighlight = rowHoverHighlight
        self.onHoverRowChange = onHoverRowChange
    }
    
    public func makeCoordinator() -> FileListThumbnailController {
        let controller = FileListThumbnailController()
        FileListContentHostSupport.wireCallbacks(
            controller,
            onOpenRow: onOpenRow,
            onVisibleDirectoryPathsChanged: onVisibleDirectoryPathsChanged,
            onHoverRowChange: onHoverRowChange
        )
        controller.onCellSizeChange = onCellSizeChange
        return controller
    }
    
    public func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.makeScrollView()
    }
    
    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let controller = context.coordinator
        FileListContentHostSupport.wireCallbacks(
            controller,
            onOpenRow: onOpenRow,
            onVisibleDirectoryPathsChanged: onVisibleDirectoryPathsChanged,
            onHoverRowChange: onHoverRowChange
        )
        controller.onCellSizeChange = onCellSizeChange
        controller.update(
            rows: rows,
            interaction: interaction,
            selectionGet: selectionGet,
            selectionSet: selectionSet,
            preferencesStore: preferencesStore,
            cellSize: cellSize,
            preferWorkspaceIcons: preferWorkspaceIcons,
            rowHoverHighlight: rowHoverHighlight
        )
        controller.refreshDirectorySizeColumnIfNeeded(directorySizeProvider)
        controller.refreshDirectoryItemCountColumnIfNeeded(directoryItemCountProvider)
    }

    public static func dismantleNSView(_ nsView: NSScrollView, coordinator: FileListThumbnailController) {
        coordinator.prepareForDismantle()
    }
}
