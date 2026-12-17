import SwiftUI

/// 右/底停靠区共用的标签芯片：标题、选中态、关闭、拖放钩子与上下文菜单。
struct DockTabChip<ContextMenuContent: View>: View {
    let title: String
    let isSelected: Bool
    let height: CGFloat
    let isDropTargeted: Bool
    var fixedSizeHorizontally: Bool = false
    let onSelect: () -> Void
    let onClose: () -> Void
    let onDrag: () -> NSItemProvider
    let dropDelegate: DockPanelDropDelegate
    @ViewBuilder let contextMenuContent: () -> ContextMenuContent

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .lineLimit(1)
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .fixedSize(horizontal: fixedSizeHorizontally, vertical: false)
                .contentShape(Rectangle())
                .onTapGesture(perform: onSelect)

            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.secondary.opacity(0.85))
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
        }
        .padding(.horizontal, 10)
        .frame(height: height)
        .modifier(DockTabChipHorizontalSizing(fixedSizeHorizontally: fixedSizeHorizontally))
        .background(
            Rectangle()
                .fill(isSelected ? Color(nsColor: .windowBackgroundColor) : Color(nsColor: .controlBackgroundColor))
        )
        // 底边强调线：右/底宿主共用，选中态一眼可辨，不挤占标题区。
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isSelected ? Color.accentColor : Color.clear)
                .frame(height: 2)
                .accessibilityHidden(true)
        }
        .dockDropHighlight(isDropTargeted, cornerRadius: 0)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onDrag(onDrag)
        .onDrop(of: DockPanelDragPayload.readableTypes, delegate: dropDelegate)
        .contextMenu {
            contextMenuContent()
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DockTabChipHorizontalSizing: ViewModifier {
    let fixedSizeHorizontally: Bool

    func body(content: Content) -> some View {
        if fixedSizeHorizontally {
            content.fixedSize(horizontal: true, vertical: false)
        } else {
            content
        }
    }
}
