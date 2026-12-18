import SwiftUI
import UniformTypeIdentifiers

/// 右侧停靠区 Tabs 宿主顶栏：满高矩形标签 + 模式切换 + P4 拖放。
struct RightPanelTabBar: View {
    @ObservedObject var chrome: ExplorerPaneChromeState
    /// 本窗 layoutID；用于 AI 进程角标。
    var ownerLayoutID: UUID? = nil
    @ObservedObject private var jobStore = JobStore.shared
    @State private var targetedInstanceID: PanelInstanceID?
    @State private var isBarTargeted = false

    private let tabHeight = OutputPanelMetrics.titleBarHeight

    private var entries: [(id: PanelInstanceID, kind: PanelKind)] {
        chrome.trailingOrderedIDs.compactMap { id in
            guard let kind = chrome.kind(forInstance: id) else { return nil }
            return (id, kind)
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 1)
                            .frame(maxHeight: .infinity)
                    }
                    tabChip(id: entry.id, kind: entry.kind)
                }
            }
            .frame(height: tabHeight)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: tabHeight)
        .clipped()
        .background(DockTabChromeStyle.barBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DockTabChromeStyle.barSeparator)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
        .dockDropHighlight(isBarTargeted, cornerRadius: 0)
        .onDrop(
            of: DockPanelDragPayload.readableTypes,
            delegate: DockPanelDropDelegate(
                target: .trailingRegion,
                store: chrome.dockStore,
                isTargeted: $isBarTargeted
            )
        )
    }

    private func tabChip(id: PanelInstanceID, kind: PanelKind) -> some View {
        let isSelected = chrome.selectedTrailingInstanceID == id
            || (chrome.selectedTrailingInstanceID == nil && chrome.selectedTrailingKind == kind)

        let badge: Int = {
            guard kind == .ai, let ownerLayoutID else { return 0 }
            return jobStore.activeAIJobCount(ownerLayoutID: ownerLayoutID)
        }()
        return DockTabChip(
            title: kind.trailingTabTitle,
            isSelected: isSelected,
            height: tabHeight,
            isDropTargeted: targetedInstanceID == id,
            fixedSizeHorizontally: true,
            badgeCount: badge,
            onSelect: { chrome.selectTrailingInstance(id) },
            onClose: { closeInstance(id, kind: kind) },
            onDrag: {
                DockPanelDragPayload(instanceID: id, kind: kind).makeItemProvider()
            },
            dropDelegate: DockPanelDropDelegate(
                target: .trailingTab(before: id),
                store: chrome.dockStore,
                isTargeted: Binding(
                    get: { targetedInstanceID == id },
                    set: { targeted in
                        targetedInstanceID = targeted ? id : (
                            targetedInstanceID == id ? nil : targetedInstanceID
                        )
                    }
                )
            )
        ) {
            Button(L10n.Dock.Trailing.moveLeft) {
                chrome.moveTrailingKind(kind, offset: -1)
            }
            .disabled(!canMove(kind, offset: -1))

            Button(L10n.Dock.Trailing.moveRight) {
                chrome.moveTrailingKind(kind, offset: 1)
            }
            .disabled(!canMove(kind, offset: 1))

            Divider()

            Button(L10n.Dock.Move.toBottom) {
                chrome.moveInstanceToBottom(id)
            }

            Divider()

            Button(L10n.Dock.Trailing.closeTab) {
                closeInstance(id, kind: kind)
            }
        }
    }

    private func canMove(_ kind: PanelKind, offset: Int) -> Bool {
        guard let index = chrome.trailingOrderedKinds.firstIndex(of: kind) else { return false }
        let target = index + offset
        return chrome.trailingOrderedKinds.indices.contains(target)
    }

    private func closeInstance(_ id: PanelInstanceID, kind: PanelKind) {
        switch kind {
        case .preview: chrome.showPreview = false
        case .snippets: chrome.showSnippets = false
        case .git: chrome.showGit = false
        case .output, .ai:
            chrome.dockStore.closeInstance(id)
        }
    }
}
