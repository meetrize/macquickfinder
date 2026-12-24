import CoreGraphics
import Foundation

/// 顶栏在窗口变窄时的空间分配：主区图标从右向左溢入下拉菜单，剩余宽度给搜索框。
enum ToolbarResponsiveLayout {
    struct Result: Equatable {
        var visibleMain: [ToolbarVisibleEntry]
        var overflowMain: [ToolbarVisibleEntry]
        var searchFieldWidth: CGFloat
        var showsOverflowButton: Bool { !overflowMain.isEmpty }
    }

    static let trafficAndPadding: CGFloat = 96
    /// 自定义目录标题（navigation）预留；系统标题已移除，勿再按旧 inline title 宽度估算。
    static let titleReserve: CGFloat = 120
    static let trailingMargin: CGFloat = 8
    static let maxSearchFieldWidth: CGFloat = 240
    static let hideSearchBelow: CGFloat = 56
    static let overflowButtonWidth: CGFloat =
        ExplorerToolbarMetrics.iconHitSize + ExplorerToolbarMetrics.iconSpacing
    static let thumbnailSliderWidth: CGFloat = 104

    static func flatMainEntries(from layout: ToolbarLayoutConfig) -> [ToolbarVisibleEntry] {
        let groups = ToolbarMainGroup.groupedEntries(layout.items(in: .main))
        return groups.flatMap { $0 }
    }

    static func contentWidth(for entries: [ToolbarVisibleEntry]) -> CGFloat {
        let groups = ToolbarMainGroup.groupedEntries(entries)
        let iconCount = entries.count
        guard iconCount > 0 else { return 0 }
        let dividerCount = max(0, groups.count - 1)
        let slotCount = iconCount + dividerCount
        let iconsWidth = CGFloat(iconCount) * ExplorerToolbarMetrics.iconHitSize
        let dividersWidth = CGFloat(dividerCount) * 1
        let spacingWidth = CGFloat(max(0, slotCount - 1)) * ExplorerToolbarMetrics.iconSpacing
        return iconsWidth + dividersWidth + spacingWidth
    }

    static func trailingWidth(for layout: ToolbarLayoutConfig) -> CGFloat {
        var width: CGFloat = 0
        for entry in layout.items(in: .trailing) {
            if entry.id == ToolbarBuiltinID.thumbnailSizeSlider.rawValue {
                width += thumbnailSliderWidth + ExplorerToolbarMetrics.iconSpacing
            } else {
                width += ExplorerToolbarMetrics.iconHitSize + ExplorerToolbarMetrics.iconSpacing
            }
        }
        return width
    }

    static func leadingWidth(for layout: ToolbarLayoutConfig) -> CGFloat {
        let count = layout.items(in: .leading).count
        guard count > 0 else { return 0 }
        return CGFloat(count) * ExplorerToolbarMetrics.iconHitSize
            + CGFloat(count - 1) * ExplorerToolbarMetrics.iconSpacing
    }

    /// - Parameters:
    ///   - searchAccessoryWidth: 模式开关 + 过滤按钮等（不含搜索输入框）。
    static func compute(
        windowWidth: CGFloat,
        layout: ToolbarLayoutConfig,
        searchAccessoryWidth: CGFloat
    ) -> Result {
        let flat = flatMainEntries(from: layout)
        let leading = leadingWidth(for: layout)
        let trailing = trailingWidth(for: layout)
        let chrome = trafficAndPadding + titleReserve + trailingMargin
        let accessory = max(0, searchAccessoryWidth)

        // 先给搜索配件与溢出按钮预留，剩余再排主区图标与搜索输入框。
        let baseReserved = chrome + leading + trailing + accessory
        let budget = max(0, windowWidth - baseReserved)

        guard !flat.isEmpty else {
            let searchWidth = searchFieldWidth(budget: budget, iconsAndOverflow: 0)
            return Result(visibleMain: [], overflowMain: [], searchFieldWidth: searchWidth)
        }

        // 从「全部可见」试到「全部溢出」，找到第一个装得下的方案（优先显示左侧图标）。
        for visibleCount in stride(from: flat.count, through: 0, by: -1) {
            let visible = Array(flat.prefix(visibleCount))
            let overflow = Array(flat.suffix(flat.count - visibleCount))
            let hasOverflow = !overflow.isEmpty
            let iconsWidth = contentWidth(for: visible)
            let overflowWidth = hasOverflow ? overflowButtonWidth : 0
            let usedByIcons = iconsWidth + overflowWidth

            // 至少要留给搜索输入框 hideSearchBelow，否则继续少显示图标。
            // 若已全部溢出，允许搜索框被压到 0。
            let minSearchNeeded: CGFloat = hasOverflow && visibleCount == 0
                ? 0
                : (visibleCount == flat.count ? 0 : hideSearchBelow)
            if usedByIcons + minSearchNeeded <= budget || visibleCount == 0 {
                let searchWidth = searchFieldWidth(budget: budget, iconsAndOverflow: usedByIcons)
                return Result(
                    visibleMain: visible,
                    overflowMain: overflow,
                    searchFieldWidth: searchWidth
                )
            }
        }

        return Result(
            visibleMain: [],
            overflowMain: flat,
            searchFieldWidth: searchFieldWidth(budget: budget, iconsAndOverflow: overflowButtonWidth)
        )
    }

    private static func searchFieldWidth(budget: CGFloat, iconsAndOverflow: CGFloat) -> CGFloat {
        let remaining = budget - iconsAndOverflow
        guard remaining >= hideSearchBelow else { return 0 }
        return min(maxSearchFieldWidth, remaining)
    }
}
