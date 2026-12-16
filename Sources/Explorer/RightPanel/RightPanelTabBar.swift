import SwiftUI
import UniformTypeIdentifiers

/// 右侧停靠区 Tabs 宿主顶栏：满高矩形标签 + 模式切换 + P4 拖放。
struct RightPanelTabBar: View {
    @ObservedObject var chrome: ExplorerPaneChromeState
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
        .background(Color(nsColor: .controlBackgroundColor))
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
        let isTargeted = targetedInstanceID == id

        return HStack(spacing: 4) {
            Text(kind.trailingTabTitle)
                .lineLimit(1)
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(Rectangle())
                .onTapGesture {
                    chrome.selectTrailingInstance(id)
                }

            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.secondary.opacity(0.85))
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
                .onTapGesture {
                    closeInstance(id, kind: kind)
                }
        }
        .padding(.horizontal, 10)
        .frame(height: tabHeight)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            Rectangle()
                .fill(isSelected ? Color(nsColor: .windowBackgroundColor) : Color(nsColor: .controlBackgroundColor))
        )
        .dockDropHighlight(isTargeted, cornerRadius: 0)
        .contentShape(Rectangle())
        .onTapGesture {
            chrome.selectTrailingInstance(id)
        }
        .onDrag {
            DockPanelDragPayload(instanceID: id, kind: kind).makeItemProvider()
        }
        .onDrop(
            of: DockPanelDragPayload.readableTypes,
            delegate: DockPanelDropDelegate(
                target: .trailingTab(before: id),
                store: chrome.dockStore,
                isTargeted: Binding(
                    get: { targetedInstanceID == id },
                    set: { targeted in
                        targetedInstanceID = targeted ? id : (targetedInstanceID == id ? nil : targetedInstanceID)
                    }
                )
            )
        )
        .contextMenu {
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
        case .output:
            chrome.dockStore.closeInstance(id)
        }
    }
}

