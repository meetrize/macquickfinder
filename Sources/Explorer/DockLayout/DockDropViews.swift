import SwiftUI
import UniformTypeIdentifiers

/// 拖放时区域高亮描边。
struct DockDropHighlightModifier: ViewModifier {
    var isTargeted: Bool
    var cornerRadius: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 2)
                        .padding(1)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func dockDropHighlight(_ isTargeted: Bool, cornerRadius: CGFloat = 4) -> some View {
        modifier(DockDropHighlightModifier(isTargeted: isTargeted, cornerRadius: cornerRadius))
    }
}

/// 标签间插入指示（细竖线）。
struct DockTabInsertIndicator: View {
    var body: some View {
        Rectangle()
            .fill(Color.accentColor)
            .frame(width: 2)
            .frame(maxHeight: .infinity)
            .padding(.vertical, 4)
    }
}

/// 通用面板 drop：解析载荷 → Resolver → Store.apply。
struct DockPanelDropDelegate: DropDelegate {
    let target: DockDropTarget
    let store: WindowDockLayoutStore
    @Binding var isTargeted: Bool
    var onResolved: ((DockDropResolution) -> Void)?

    func validateDrop(info: DropInfo) -> Bool {
        !info.itemProviders(for: DockPanelDragPayload.readableTypes).isEmpty
    }

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        isTargeted = true
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        let providers = info.itemProviders(for: DockPanelDragPayload.readableTypes)
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
            guard let payload = DockPanelDragPayload.parseItem(item) else { return }
            Task { @MainActor in
                let resolution = store.resolveDockDrop(dragging: payload, target: target)
                onResolved?(resolution)
                _ = store.applyDockDrop(resolution)
            }
        }
        return true
    }
}
