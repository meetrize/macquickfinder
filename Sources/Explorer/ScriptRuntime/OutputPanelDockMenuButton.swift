import AppKit
import SwiftUI

/// 固定宽度的 Output 标题栏 ⋯ 按钮：用 AppKit NSMenu 弹出，避免 SwiftUI Menu 抢宽把 Job 标签挤没。
struct OutputPanelDockMenuButton: NSViewRepresentable {
    var iconColor: NSColor
    var showsMoveToTrailing: Bool
    var onMoveToTrailing: () -> Void
    var onMoveToBottom: () -> Void
    var onNewBottomPanel: () -> Void

    func makeNSView(context: Context) -> OutputPanelDockMenuNSView {
        let view = OutputPanelDockMenuNSView()
        context.coordinator.apply(to: view)
        return view
    }

    func updateNSView(_ nsView: OutputPanelDockMenuNSView, context: Context) {
        context.coordinator.apply(to: nsView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator {
        var parent: OutputPanelDockMenuButton

        init(parent: OutputPanelDockMenuButton) {
            self.parent = parent
        }

        func apply(to view: OutputPanelDockMenuNSView) {
            view.iconColor = parent.iconColor
            view.showsMoveToTrailing = parent.showsMoveToTrailing
            view.onMoveToTrailing = parent.onMoveToTrailing
            view.onMoveToBottom = parent.onMoveToBottom
            view.onNewBottomPanel = parent.onNewBottomPanel
            view.refreshIcon()
        }
    }
}

final class OutputPanelDockMenuNSView: NSView {
    var iconColor: NSColor = .labelColor
    var showsMoveToTrailing = true
    var onMoveToTrailing: (() -> Void)?
    var onMoveToBottom: (() -> Void)?
    var onNewBottomPanel: (() -> Void)?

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
        imageView.contentTintColor = iconColor
    }

    @objc private func handleClick() {
        let menu = NSMenu()
        if showsMoveToTrailing {
            let item = NSMenuItem(
                title: L10n.Dock.Move.toTrailing,
                action: #selector(moveToTrailing),
                keyEquivalent: ""
            )
            item.target = self
            menu.addItem(item)
        } else {
            let item = NSMenuItem(
                title: L10n.Dock.Move.toBottom,
                action: #selector(moveToBottom),
                keyEquivalent: ""
            )
            item.target = self
            menu.addItem(item)
        }
        let newItem = NSMenuItem(
            title: L10n.Dock.Output.newBottomPanel,
            action: #selector(newBottomPanel),
            keyEquivalent: ""
        )
        newItem.target = self
        menu.addItem(newItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 2), in: self)
    }

    @objc private func moveToTrailing() { onMoveToTrailing?() }
    @objc private func moveToBottom() { onMoveToBottom?() }
    @objc private func newBottomPanel() { onNewBottomPanel?() }
}
