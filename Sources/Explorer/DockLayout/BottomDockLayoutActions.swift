import CoreGraphics
import Foundation

/// 底部分栏/合并动作的单一入口，供宿主标题栏、⋯ 菜单与工具栏复用。
@MainActor
enum BottomDockLayoutActions {
    /// 工具栏无法读到底部 Geometry 宽度时的宽松回退；真正限制仍是「≥2 面板」与列数上限。
    static let unknownWidthFallback: CGFloat = 10_000

    static func canSplit(
        _ store: WindowDockLayoutStore,
        availableWidth: CGFloat? = nil
    ) -> Bool {
        store.canSplitBottom(availableWidth: availableWidth ?? unknownWidthFallback)
    }

    @discardableResult
    static func split(
        _ store: WindowDockLayoutStore,
        availableWidth: CGFloat? = nil
    ) -> BottomSplitResult {
        store.splitBottomColumn(availableWidth: availableWidth ?? unknownWidthFallback)
    }

    @discardableResult
    static func merge(_ store: WindowDockLayoutStore) -> BottomSplitResult {
        store.mergeBottomColumnsToTabs()
    }

    /// 先选中实例再拆分，使该标签进入新栏（右栏 / 新列）。
    @discardableResult
    static func splitSelecting(
        _ store: WindowDockLayoutStore,
        instanceID: PanelInstanceID,
        columnID: DockColumnID?,
        availableWidth: CGFloat? = nil
    ) -> BottomSplitResult {
        store.selectBottomInstance(instanceID, inColumn: columnID)
        return split(store, availableWidth: availableWidth)
    }
}
