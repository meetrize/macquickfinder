import AppKit
import SwiftUI

/// 底部宿主标题栏 ⋯：固定宽度 AppKit 菜单，避免 SwiftUI Menu 挤掉标签。
struct BottomDockHostMenuButton: NSViewRepresentable {
    var canSplit: Bool
    var isColumns: Bool
    var onMoveToTrailing: () -> Void
    var onNewBottomPanel: () -> Void
    var onSplit: () -> Void
    var onMerge: () -> Void

    func makeNSView(context: Context) -> BottomDockHostMenuNSView {
        let view = BottomDockHostMenuNSView()
        context.coordinator.apply(to: view)
        return view
    }

    func updateNSView(_ nsView: BottomDockHostMenuNSView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.apply(to: nsView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator {
        var parent: BottomDockHostMenuButton

        init(parent: BottomDockHostMenuButton) {
            self.parent = parent
        }

        func apply(to view: BottomDockHostMenuNSView) {
            view.canSplit = parent.canSplit
            view.isColumns = parent.isColumns
            view.onMoveToTrailing = parent.onMoveToTrailing
            view.onNewBottomPanel = parent.onNewBottomPanel
            view.onSplit = parent.onSplit
            view.onMerge = parent.onMerge
            view.refreshIcon()
        }
    }
}

final class BottomDockHostMenuNSView: NSView {
    var canSplit = false
    var isColumns = false
    var onMoveToTrailing: (() -> Void)?
    var onNewBottomPanel: (() -> Void)?
    var onSplit: (() -> Void)?
    var onMerge: (() -> Void)?

    private let imageView = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        focusRingType = .none

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyDown
        addSubview(imageView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: OutputPanelMetrics.titleBarIconWidth),
            heightAnchor.constraint(equalToConstant: OutputPanelMetrics.titleBarHeight),
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 14),
            imageView.heightAnchor.constraint(equalToConstant: 14),
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleClick))
        addGestureRecognizer(click)
        refreshIcon()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: OutputPanelMetrics.titleBarIconWidth, height: OutputPanelMetrics.titleBarHeight)
    }

    func refreshIcon() {
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        if let image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            image.isTemplate = true
            imageView.image = image
        }
        imageView.contentTintColor = .labelColor
    }

    @objc private func handleClick() {
        let menu = NSMenu()
        // 布局操作放最前，避免「左右双栏」被埋在搬家项后面。
        if isColumns {
            menu.addItem(item(L10n.Dock.Bottom.mergeTabs, #selector(mergeTabs)))
            let splitMore = item(L10n.Dock.Bottom.moveToNewColumn, #selector(splitColumns))
            splitMore.isEnabled = canSplit
            menu.addItem(splitMore)
        } else {
            let split = item(L10n.Dock.Bottom.splitColumns, #selector(splitColumns))
            split.isEnabled = canSplit
            menu.addItem(split)
        }
        menu.addItem(.separator())
        menu.addItem(item(L10n.Dock.Move.toTrailing, #selector(moveToTrailing)))
        menu.addItem(item(L10n.Dock.Output.newBottomPanel, #selector(newBottomPanel)))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 2), in: self)
    }

    private func item(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func moveToTrailing() { onMoveToTrailing?() }
    @objc private func newBottomPanel() { onNewBottomPanel?() }
    @objc private func splitColumns() { onSplit?() }
    @objc private func mergeTabs() { onMerge?() }
}
