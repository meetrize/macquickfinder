import AppKit
import SwiftUI
import FileList

enum PreviewChromePlacement {
    case inlinePanel
    case detachedWindow
}

struct PreviewChromeActions {
    var onToggleCollapse: (() -> Void)?
    var onBackFromFolderChild: () -> Void = {}
    var onRevealInFileList: (() -> Void)?
    var onDetach: (() -> Void)?
    var onDock: (() -> Void)?
    /// 标签宿主已有关闭时传 `nil`，不画标题栏关闭钮。
    var onClose: (() -> Void)?
}

/// 内联侧栏与独立窗口共用的预览顶栏（标题 + 溢出工具栏 + 窗口动作）。
/// 窄宽时：搜索框收缩 → 次要按钮隐藏；关闭按钮始终保留在可视区内。
struct PreviewChromeView: View {
    @ObservedObject var session: PreviewSession
    let title: String
    let titleMaxWidth: CGFloat
    let isContentCollapsed: Bool
    let placement: PreviewChromePlacement
    let actions: PreviewChromeActions

    private var showsToolbarItems: Bool {
        switch placement {
        case .inlinePanel:
            return !isContentCollapsed
        case .detachedWindow:
            return true
        }
    }

    var body: some View {
        GeometryReader { geo in
            let contentWidth = max(0, geo.size.width)
            chromeRow(availableWidth: contentWidth)
        }
        .frame(height: PanelTopBarMetrics.contentHeight)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, RightPanelChromeMetrics.horizontalPadding)
        .padding(.vertical, PanelTopBarMetrics.verticalPadding)
    }

    @ViewBuilder
    private func chromeRow(availableWidth: CGFloat) -> some View {
        let icon = RightPanelChromeMetrics.iconButtonWidth
        let spacing = RightPanelChromeMetrics.spacing

        let showsCollapse = placement == .inlinePanel && actions.onToggleCollapse != nil
        let showsClose = actions.onClose != nil
        let showsBack = session.isShowingFolderChildPreview
        let showsDetach = placement == .inlinePanel && actions.onDetach != nil
        let showsReveal = placement == .detachedWindow && actions.onRevealInFileList != nil
        let showsDock = placement == .detachedWindow && actions.onDock != nil

        // 关闭按钮有则预留；其余按剩余宽度显隐。
        let reserved =
            (showsClose ? icon : 0)
            + (showsCollapse ? icon + spacing : 0)
            + (showsBack ? icon + spacing : 0)
            + spacing
        let remainingAfterChrome = max(0, availableWidth - reserved)
        let showSecondaryWindowActions = availableWidth >= RightPanelChromeMetrics.secondaryActionsRevealWidth
        let secondaryCount =
            (showsDetach && showSecondaryWindowActions ? 1 : 0)
            + (showsReveal && showSecondaryWindowActions ? 1 : 0)
            + (showsDock && showSecondaryWindowActions ? 1 : 0)
        let secondaryReserve = CGFloat(secondaryCount) * (icon + spacing)

        let middleBudget = max(0, remainingAfterChrome - secondaryReserve)
        let layout = Self.resolveToolbarLayout(
            title: title,
            titleMaxWidth: titleMaxWidth,
            middleBudget: middleBudget,
            spacing: spacing,
            icon: icon,
            wantsSearch: showsToolbarItems
                && session.toolbarFileItem.map { session.showsPreviewTextSearch(for: $0) } == true,
            wantsEpub: showsToolbarItems
                && session.toolbarFileItem.map { session.showsEpubChapterPicker(for: $0) } == true,
            wantsOverflow: showsToolbarItems && session.toolbarFileItem != nil
        )

        HStack(spacing: spacing) {
            if showsCollapse, let onToggleCollapse = actions.onToggleCollapse {
                Button(action: onToggleCollapse) {
                    Image(systemName: isContentCollapsed ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)
                .focusable(false)
                .frame(width: icon, height: PanelTopBarMetrics.contentHeight)
                .contentShape(Rectangle())
                .instantHoverTooltip(isContentCollapsed ? L10n.Preview.Chrome.expand : L10n.Preview.Chrome.collapse)
                .layoutPriority(8)
            }

            if showsBack {
                PreviewFocuslessIconButton(
                    systemImageName: "arrow.uturn.backward",
                    accessibilityLabel: L10n.Preview.Chrome.backToFolder,
                    action: actions.onBackFromFolderChild
                )
                .instantHoverTooltip(L10n.Preview.Chrome.backToFolder)
                .layoutPriority(8)
            }

            Text(title)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 0, maxWidth: layout.titleBudget, alignment: .leading)
                .layoutPriority(2)
                .help(title)

            if let archiveSelectionCaption = session.archiveSelectionCaption,
               middleBudget > layout.titleBudget + layout.searchWidth + 64 {
                Text(archiveSelectionCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }

            Spacer(minLength: 0)
                .layoutPriority(0)

            if layout.showEpub {
                PreviewEpubChapterMenu(session: session)
                    .layoutPriority(3)
            }

            if layout.showOverflowToolbar, let item = session.toolbarFileItem {
                PreviewToolbarOverflowLayout(
                    spacing: 4,
                    items: session.previewToolbarItems(for: item)
                )
                .frame(minWidth: 0, maxWidth: layout.overflowMaxWidth, alignment: .trailing)
                .layoutPriority(3)
            }

            if layout.showSearch {
                PreviewTextSearchToolbarControls(session: session, maxWidth: layout.searchWidth)
                    .layoutPriority(4)
            }

            if showSecondaryWindowActions {
                if showsDetach, let onDetach = actions.onDetach {
                    PreviewFocuslessIconButton(
                        systemImageName: "arrow.up.right.square",
                        accessibilityLabel: L10n.Preview.Chrome.detach,
                        action: onDetach
                    )
                    .instantHoverTooltip(L10n.Preview.Chrome.detach)
                    .fixedSize()
                    .layoutPriority(5)
                }

                if showsReveal, let onRevealInFileList = actions.onRevealInFileList {
                    PreviewFocuslessIconButton(
                        systemImageName: "list.bullet.rectangle",
                        accessibilityLabel: L10n.Preview.Chrome.revealInFileList,
                        action: onRevealInFileList
                    )
                    .instantHoverTooltip(L10n.Preview.Chrome.revealInFileList)
                    .fixedSize()
                    .layoutPriority(5)
                }

                if showsDock, let onDock = actions.onDock {
                    PreviewFocuslessIconButton(
                        systemImageName: "sidebar.right",
                        accessibilityLabel: L10n.Preview.Chrome.dockBack,
                        action: onDock
                    )
                    .instantHoverTooltip(L10n.Preview.Chrome.dockBack)
                    .fixedSize()
                    .layoutPriority(5)
                }
            }

            if showsClose, let onClose = actions.onClose {
                PreviewFocuslessIconButton(
                    systemImageName: "xmark",
                    accessibilityLabel: placement == .detachedWindow
                        ? L10n.Preview.Chrome.closeWindow
                        : L10n.Preview.Chrome.closePreview,
                    action: onClose
                )
                .instantHoverTooltip(
                    placement == .detachedWindow
                        ? L10n.Preview.Chrome.closeWindow
                        : L10n.Preview.Chrome.closePreview
                )
                .fixedSize()
                .layoutPriority(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .clipped()
    }

    private struct ToolbarLayout {
        var titleBudget: CGFloat
        var showSearch: Bool
        var searchWidth: CGFloat
        var showEpub: Bool
        var showOverflowToolbar: Bool
        var overflowMaxWidth: CGFloat
    }

    /// 优先保证文件名完整显示；搜索靠右。面板变窄时先压缩搜索，再省略文件名。
    private static func resolveToolbarLayout(
        title: String,
        titleMaxWidth: CGFloat,
        middleBudget: CGFloat,
        spacing: CGFloat,
        icon: CGFloat,
        wantsSearch: Bool,
        wantsEpub: Bool,
        wantsOverflow: Bool
    ) -> ToolbarLayout {
        let minTitle = RightPanelChromeMetrics.titleMinWidth
        let overflowFloor = wantsOverflow ? RightPanelChromeMetrics.overflowToolbarFloor : 0
        let preferredTitle = min(titleMaxWidth, max(minTitle, measuredTitleWidth(title)))

        let epubCostIfShown = wantsEpub ? icon + spacing : 0
        let overflowCostIfShown = overflowFloor > 0 ? overflowFloor + spacing : 0

        // 1) 搜索：在保住最小文件名后，尽量给到理想宽度；不够则压缩，再不够则隐藏。
        let spaceForSearch = max(
            0,
            middleBudget - preferredTitle - spacing - epubCostIfShown - overflowCostIfShown
        )
        let showSearch: Bool
        let searchWidth: CGFloat
        if wantsSearch, spaceForSearch >= RightPanelChromeMetrics.searchIdealWidth {
            showSearch = true
            searchWidth = RightPanelChromeMetrics.searchIdealWidth
        } else if wantsSearch {
            // 文件名保 preferred；搜索吃剩余（可压到 min）。
            let squeezed = max(
                0,
                middleBudget - minTitle - spacing - epubCostIfShown - overflowCostIfShown
            )
            if squeezed >= RightPanelChromeMetrics.searchMinWidth {
                showSearch = true
                searchWidth = min(RightPanelChromeMetrics.searchIdealWidth, squeezed)
            } else {
                showSearch = false
                searchWidth = 0
            }
        } else {
            showSearch = false
            searchWidth = 0
        }
        let searchCost = showSearch ? searchWidth + spacing : 0

        // 2) Epub
        let remainingAfterSearch = max(0, middleBudget - searchCost)
        let showEpub = wantsEpub
            && remainingAfterSearch >= minTitle + spacing + icon + overflowCostIfShown
        let epubCost = showEpub ? icon + spacing : 0

        // 3) 标题 vs 溢出工具栏：优先完整文件名，工具栏拿剩余。
        let remaining = max(0, middleBudget - searchCost - epubCost)
        let showOverflowToolbar = wantsOverflow && remaining >= minTitle + spacing + overflowFloor
        let titleBudget: CGFloat
        let overflowMaxWidth: CGFloat
        if showOverflowToolbar {
            if remaining >= preferredTitle + spacing + overflowFloor {
                titleBudget = preferredTitle
                overflowMaxWidth = remaining - preferredTitle - spacing
            } else {
                titleBudget = max(minTitle, remaining - overflowFloor - spacing)
                overflowMaxWidth = max(overflowFloor, remaining - titleBudget - spacing)
            }
        } else {
            titleBudget = min(titleMaxWidth, max(minTitle, remaining))
            overflowMaxWidth = 0
        }

        return ToolbarLayout(
            titleBudget: titleBudget,
            showSearch: showSearch,
            searchWidth: searchWidth,
            showEpub: showEpub,
            showOverflowToolbar: showOverflowToolbar,
            overflowMaxWidth: overflowMaxWidth
        )
    }

    private static func measuredTitleWidth(_ title: String) -> CGFloat {
        let font = NSFont.preferredFont(forTextStyle: .callout)
        let width = (title as NSString).size(withAttributes: [.font: font]).width
        return ceil(width) + 4
    }
}
