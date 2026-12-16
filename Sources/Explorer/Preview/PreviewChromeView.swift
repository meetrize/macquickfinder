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
        let titleBudget = min(titleMaxWidth, max(24, middleBudget * 0.35))
        let afterTitle = max(0, middleBudget - titleBudget - spacing)

        let wantsSearch = showsToolbarItems
            && session.toolbarFileItem.map { session.showsPreviewTextSearch(for: $0) } == true
        let wantsEpub = showsToolbarItems
            && session.toolbarFileItem.map { session.showsEpubChapterPicker(for: $0) } == true
        let showEpub = wantsEpub && afterTitle >= icon + RightPanelChromeMetrics.searchRevealWidth
        let epubReserve = showEpub ? icon + spacing : 0

        let searchBudget = max(0, afterTitle - epubReserve)
        let showSearch = wantsSearch && searchBudget >= RightPanelChromeMetrics.searchMinWidth
        let searchWidth = showSearch
            ? min(RightPanelChromeMetrics.searchIdealWidth, searchBudget)
            : 0
        let afterSearch = max(0, searchBudget - (showSearch ? searchWidth + spacing : 0))
        let showOverflowToolbar = showsToolbarItems
            && session.toolbarFileItem != nil
            && afterSearch >= 28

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
                .frame(minWidth: 0, maxWidth: titleBudget, alignment: .leading)
                .layoutPriority(0)

            if let archiveSelectionCaption = session.archiveSelectionCaption, middleBudget > titleBudget + 48 {
                Text(archiveSelectionCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }

            Spacer(minLength: 0)

            if showEpub {
                PreviewEpubChapterMenu(session: session)
                    .layoutPriority(1)
            }

            if showSearch {
                PreviewTextSearchToolbarControls(session: session, maxWidth: searchWidth)
                    .layoutPriority(1)
            }

            if showOverflowToolbar, let item = session.toolbarFileItem {
                PreviewToolbarOverflowLayout(
                    spacing: 4,
                    items: session.previewToolbarItems(for: item)
                )
                .frame(minWidth: 0, maxWidth: afterSearch, alignment: .trailing)
                .layoutPriority(1)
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
}
