import AppKit
import SwiftUI

/// 右/底停靠区标签栏配色：浅灰栏底 + 选中白底，避免未选标签与内容区糊成一片。
enum DockTabChromeStyle {
    /// 标签栏浅灰底（随外观自适应）。
    static var barBackground: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(calibratedWhite: 0.17, alpha: 1)
                : NSColor(calibratedWhite: 0.90, alpha: 1)
        })
    }

    /// 选中标签：白底贴内容区，与灰栏形成对比。
    static var selectedTabBackground: Color {
        Color(nsColor: .controlBackgroundColor)
    }

    /// 未选标签：透出栏底灰，不再单独铺白。
    static var unselectedTabBackground: Color { .clear }

    static var barSeparator: Color {
        Color(nsColor: .separatorColor).opacity(0.55)
    }
}

/// 右/底停靠区共用的标签芯片：标题、选中态、关闭、拖放钩子与上下文菜单。
struct DockTabChip<ContextMenuContent: View>: View {
    let title: String
    let isSelected: Bool
    let height: CGFloat
    let isDropTargeted: Bool
    var fixedSizeHorizontally: Bool = false
    /// 可选角标（如 AI 运行中进程数）。
    var badgeCount: Int = 0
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

            if badgeCount > 0 {
                Text(badgeCount > 9 ? "9+" : "\(badgeCount)")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange))
            }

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
                .fill(isSelected
                    ? DockTabChromeStyle.selectedTabBackground
                    : DockTabChromeStyle.unselectedTabBackground)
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
