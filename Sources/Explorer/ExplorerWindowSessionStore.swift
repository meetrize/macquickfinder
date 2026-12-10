import Combine
import Foundation
import FileList
import SwiftUI

/// 单窗口（标签）会话中枢：选中状态的唯一真相来源。
///
/// 设计约束（多标签性能）：
/// - `ContentView` **禁止**在 `body` 里读 `@Published` 字段，否则一点文件整树重建。
/// - 列表 AppKit 先改选中高亮，再 `commitSelection` 写回本 store。
/// - 只有需要选中的叶子视图（FileList / PreviewLane / 右栏显隐）订阅本对象。
@MainActor
final class ExplorerWindowSessionStore: ObservableObject {
    @Published private(set) var selection: Set<FileItem.ID> = []
    /// 单调递增；预览车道可用 epoch 做对账，避免过期 commit。
    @Published private(set) var selectionEpoch: UInt = 0

    init(selection: Set<FileItem.ID> = []) {
        self.selection = selection
    }

    var selectionBinding: Binding<Set<FileItem.ID>> {
        Binding(
            get: { self.selection },
            set: { self.commitSelection($0) }
        )
    }

    func commitSelection(_ ids: Set<FileItem.ID>) {
        guard selection != ids else { return }
        selection = ids
        selectionEpoch &+= 1
    }

    func clearSelection() {
        commitSelection([])
    }

    func subtractFromSelection(_ removed: Set<FileItem.ID>) {
        guard !removed.isEmpty else { return }
        var next = selection
        next.subtract(removed)
        commitSelection(next)
    }

    func contains(_ id: FileItem.ID) -> Bool {
        selection.contains(id)
    }

    /// 按 listing 顺序取首个真实选中项 ID（多选时主预览文件稳定）。
    func primaryPreviewID(in items: [FileItem]) -> FileItem.ID? {
        for item in items where selection.contains(item.id) && !item.isParentDirectoryEntry {
            return item.id
        }
        return FileItem.resolveSelection(ids: selection, from: items)
            .first { !$0.isParentDirectoryEntry }?
            .id
    }

    func hasRealSelection(in items: [FileItem]) -> Bool {
        FileItem.hasRealSelection(ids: selection, in: items)
    }

    func selectedItems(from items: [FileItem]) -> [FileItem] {
        FileItem.resolveSelection(ids: selection, from: items)
    }
}

/// ContentView 用 `@State` 持有引用：store 内部 `@Published` 变化**不会**让 ContentView 整树刷新。
/// 需要选中的叶子再 `@ObservedObject` 订阅 `store`。
@MainActor
final class ExplorerWindowSessionHolder {
    let store = ExplorerWindowSessionStore()
}
