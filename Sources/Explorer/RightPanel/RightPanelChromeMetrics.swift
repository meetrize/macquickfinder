import CoreGraphics

/// 右侧面板顶栏在窄宽下的尺寸约定：关闭按钮始终可见，搜索可收缩，次要控件可隐藏。
enum RightPanelChromeMetrics {
    static let iconButtonWidth: CGFloat = 22
    static let spacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 10
    static let verticalPadding: CGFloat = PanelTopBarMetrics.verticalPadding

    /// 面板最小拖拽宽度：折叠 + 短标题 + 关闭 + 内边距。
    static let minPanelWidth: CGFloat = 168

    /// 预览顶栏：再显示「弹出」等次要按钮所需的大致宽度。
    static let secondaryActionsRevealWidth: CGFloat = 260

    /// 预览顶栏：再挂搜索框所需的大致剩余宽度。
    static let searchRevealWidth: CGFloat = 120

    static let searchIdealWidth: CGFloat = 220
    static let searchMinWidth: CGFloat = 72
    /// 窄到一定程度后隐藏匹配计数与上下翻页，只留输入。
    static let searchCompactBelow: CGFloat = 140

    /// 文件名标题最小可视宽度；更窄时优先压缩/隐藏搜索，而不是一上来就省略文件名。
    static let titleMinWidth: CGFloat = 48

    /// 溢出工具栏（图标按钮区）保底宽度。
    static let overflowToolbarFloor: CGFloat = 28
}
