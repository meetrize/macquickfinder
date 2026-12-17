import AppKit
import SwiftUI

/// 在窗口 unified toolbar 区域拦截右键：
/// - 正常模式：自定义项可更换图标；空白处弹出「自定义工具栏…」
/// - 自定义模式：在自定义打开应用 / 快捷方式图标上弹出编辑、更换图标或删除
struct ToolbarContextMenuInstaller: NSViewRepresentable {
    @Binding var hostWindow: NSWindow?
    @ObservedObject var store: ToolbarCustomizationStore
    let onCustomize: () -> Void
    let onEditOpenApp: (CustomOpenAppAction) -> Void
    let onDeleteOpenApp: (CustomOpenAppAction) -> Void
    let onDeleteOpenShortcut: (CustomOpenShortcutAction) -> Void
    let onChangeOpenAppIcon: (CustomOpenAppAction) -> Void
    let onChangeOpenShortcutIcon: (CustomOpenShortcutAction) -> Void
    let onResetOpenAppIcon: (CustomOpenAppAction) -> Void
    let onResetOpenShortcutIcon: (CustomOpenShortcutAction) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            store: store,
            onCustomize: onCustomize,
            onEditOpenApp: onEditOpenApp,
            onDeleteOpenApp: onDeleteOpenApp,
            onDeleteOpenShortcut: onDeleteOpenShortcut,
            onChangeOpenAppIcon: onChangeOpenAppIcon,
            onChangeOpenShortcutIcon: onChangeOpenShortcutIcon,
            onResetOpenAppIcon: onResetOpenAppIcon,
            onResetOpenShortcutIcon: onResetOpenShortcutIcon
        )
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.onWindowChange = { [weak coordinator = context.coordinator] in
            coordinator?.syncMonitor(targetWindow: coordinator?.anchorView?.window)
        }
        context.coordinator.anchorView = view
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.anchorView = nsView
        context.coordinator.store = store
        context.coordinator.onCustomize = onCustomize
        context.coordinator.onEditOpenApp = onEditOpenApp
        context.coordinator.onDeleteOpenApp = onDeleteOpenApp
        context.coordinator.onDeleteOpenShortcut = onDeleteOpenShortcut
        context.coordinator.onChangeOpenAppIcon = onChangeOpenAppIcon
        context.coordinator.onChangeOpenShortcutIcon = onChangeOpenShortcutIcon
        context.coordinator.onResetOpenAppIcon = onResetOpenAppIcon
        context.coordinator.onResetOpenShortcutIcon = onResetOpenShortcutIcon
        context.coordinator.syncMonitor(targetWindow: hostWindow ?? nsView.window)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stopMonitor()
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var anchorView: NSView?
        var store: ToolbarCustomizationStore
        var onCustomize: () -> Void
        var onEditOpenApp: (CustomOpenAppAction) -> Void
        var onDeleteOpenApp: (CustomOpenAppAction) -> Void
        var onDeleteOpenShortcut: (CustomOpenShortcutAction) -> Void
        var onChangeOpenAppIcon: (CustomOpenAppAction) -> Void
        var onChangeOpenShortcutIcon: (CustomOpenShortcutAction) -> Void
        var onResetOpenAppIcon: (CustomOpenAppAction) -> Void
        var onResetOpenShortcutIcon: (CustomOpenShortcutAction) -> Void
        private var monitor: Any?
        private weak var monitoredWindow: NSWindow?

        init(
            store: ToolbarCustomizationStore,
            onCustomize: @escaping () -> Void,
            onEditOpenApp: @escaping (CustomOpenAppAction) -> Void,
            onDeleteOpenApp: @escaping (CustomOpenAppAction) -> Void,
            onDeleteOpenShortcut: @escaping (CustomOpenShortcutAction) -> Void,
            onChangeOpenAppIcon: @escaping (CustomOpenAppAction) -> Void,
            onChangeOpenShortcutIcon: @escaping (CustomOpenShortcutAction) -> Void,
            onResetOpenAppIcon: @escaping (CustomOpenAppAction) -> Void,
            onResetOpenShortcutIcon: @escaping (CustomOpenShortcutAction) -> Void
        ) {
            self.store = store
            self.onCustomize = onCustomize
            self.onEditOpenApp = onEditOpenApp
            self.onDeleteOpenApp = onDeleteOpenApp
            self.onDeleteOpenShortcut = onDeleteOpenShortcut
            self.onChangeOpenAppIcon = onChangeOpenAppIcon
            self.onChangeOpenShortcutIcon = onChangeOpenShortcutIcon
            self.onResetOpenAppIcon = onResetOpenAppIcon
            self.onResetOpenShortcutIcon = onResetOpenShortcutIcon
        }

        func syncMonitor(targetWindow: NSWindow?) {
            let resolvedWindow = targetWindow ?? anchorView?.window
            guard resolvedWindow !== monitoredWindow else { return }
            stopMonitor()
            monitoredWindow = resolvedWindow
            guard resolvedWindow != nil else { return }
            startMonitor()
        }

        func startMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
                self?.handleRightMouseDown(event) ?? event
            }
        }

        func stopMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func handleRightMouseDown(_ event: NSEvent) -> NSEvent? {
            guard let window = event.window else { return event }
            guard window === monitoredWindow || window === anchorView?.window else { return event }
            guard ToolbarContextMenuHitTesting.isToolbarClick(event, in: window) else { return event }

            if store.isCustomizing {
                return handleCustomizingRightClick(event, in: window)
            }

            if let itemID = ToolbarContextMenuHitTesting.toolbarItemID(
                at: event.locationInWindow,
                in: window
            ), let menu = makeNormalModeCustomItemMenu(for: itemID) {
                popUp(menu, for: event, in: window)
                return nil
            }

            let menu = NSMenu()
            let item = NSMenuItem(
                title: L10n.Toolbar.customize,
                action: #selector(handleCustomizeMenuItem),
                keyEquivalent: ""
            )
            item.target = self
            menu.addItem(item)

            popUp(menu, for: event, in: window)
            return nil
        }

        private func makeNormalModeCustomItemMenu(for itemID: String) -> NSMenu? {
            let layout = store.workingLayout
            if let action = layout.customAction(for: itemID) {
                let menu = NSMenu()
                appendChangeIconItems(
                    to: menu,
                    uuidString: action.id.uuidString,
                    hasCustomIcon: action.customIconPath != nil,
                    changeSelector: #selector(handleChangeOpenAppIconItem(_:)),
                    resetSelector: #selector(handleResetOpenAppIconItem(_:))
                )
                let editItem = NSMenuItem(
                    title: L10n.Toolbar.openAppEdit,
                    action: #selector(handleEditOpenAppItem(_:)),
                    keyEquivalent: ""
                )
                editItem.target = self
                editItem.representedObject = action.id.uuidString
                menu.addItem(editItem)
                menu.addItem(.separator())
                let customizeItem = NSMenuItem(
                    title: L10n.Toolbar.customize,
                    action: #selector(handleCustomizeMenuItem),
                    keyEquivalent: ""
                )
                customizeItem.target = self
                menu.addItem(customizeItem)
                return menu
            }

            if let shortcut = layout.customShortcut(for: itemID) {
                let menu = NSMenu()
                appendChangeIconItems(
                    to: menu,
                    uuidString: shortcut.id.uuidString,
                    hasCustomIcon: shortcut.customIconPath != nil,
                    changeSelector: #selector(handleChangeOpenShortcutIconItem(_:)),
                    resetSelector: #selector(handleResetOpenShortcutIconItem(_:))
                )
                menu.addItem(.separator())
                let customizeItem = NSMenuItem(
                    title: L10n.Toolbar.customize,
                    action: #selector(handleCustomizeMenuItem),
                    keyEquivalent: ""
                )
                customizeItem.target = self
                menu.addItem(customizeItem)
                return menu
            }

            return nil
        }

        private func handleCustomizingRightClick(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
            let workingLayout = store.workingLayout
            guard let itemID = ToolbarContextMenuHitTesting.toolbarItemID(
                at: event.locationInWindow,
                in: window
            ) else {
                // 放行给 SwiftUI chip 上的 .contextMenu（新拖入项 Frame 可能尚未就绪）。
                return event
            }

            if let action = workingLayout.customAction(for: itemID) {
                let menu = NSMenu()
                appendChangeIconItems(
                    to: menu,
                    uuidString: action.id.uuidString,
                    hasCustomIcon: action.customIconPath != nil,
                    changeSelector: #selector(handleChangeOpenAppIconItem(_:)),
                    resetSelector: #selector(handleResetOpenAppIconItem(_:))
                )
                let editItem = NSMenuItem(
                    title: L10n.Toolbar.openAppEdit,
                    action: #selector(handleEditOpenAppItem(_:)),
                    keyEquivalent: ""
                )
                editItem.target = self
                editItem.representedObject = action.id.uuidString
                menu.addItem(editItem)

                let deleteItem = NSMenuItem(
                    title: L10n.Action.delete,
                    action: #selector(handleDeleteOpenAppItem(_:)),
                    keyEquivalent: ""
                )
                deleteItem.target = self
                deleteItem.representedObject = action.id.uuidString
                menu.addItem(deleteItem)

                popUp(menu, for: event, in: window)
                return nil
            }

            if let shortcut = workingLayout.customShortcut(for: itemID) {
                let menu = NSMenu()
                appendChangeIconItems(
                    to: menu,
                    uuidString: shortcut.id.uuidString,
                    hasCustomIcon: shortcut.customIconPath != nil,
                    changeSelector: #selector(handleChangeOpenShortcutIconItem(_:)),
                    resetSelector: #selector(handleResetOpenShortcutIconItem(_:))
                )
                let deleteItem = NSMenuItem(
                    title: L10n.Action.delete,
                    action: #selector(handleDeleteOpenShortcutItem(_:)),
                    keyEquivalent: ""
                )
                deleteItem.target = self
                deleteItem.representedObject = shortcut.id.uuidString
                menu.addItem(deleteItem)

                popUp(menu, for: event, in: window)
                return nil
            }

            return event
        }

        private func appendChangeIconItems(
            to menu: NSMenu,
            uuidString: String,
            hasCustomIcon: Bool,
            changeSelector: Selector,
            resetSelector: Selector
        ) {
            let changeItem = NSMenuItem(
                title: L10n.Toolbar.changeIcon,
                action: changeSelector,
                keyEquivalent: ""
            )
            changeItem.target = self
            changeItem.representedObject = uuidString
            menu.addItem(changeItem)

            if hasCustomIcon {
                let resetItem = NSMenuItem(
                    title: L10n.Toolbar.resetIcon,
                    action: resetSelector,
                    keyEquivalent: ""
                )
                resetItem.target = self
                resetItem.representedObject = uuidString
                menu.addItem(resetItem)
            }
        }

        private func popUp(_ menu: NSMenu, for event: NSEvent, in window: NSWindow) {
            let popupTarget = ToolbarContextMenuHitTesting.hitView(at: event.locationInWindow, in: window)
                ?? window.contentView
            if let popupTarget {
                NSMenu.popUpContextMenu(menu, with: event, for: popupTarget)
            }
        }

        @objc private func handleCustomizeMenuItem() {
            onCustomize()
        }

        @objc private func handleEditOpenAppItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenApps.first(where: { $0.id == actionID }) else {
                return
            }
            onEditOpenApp(action)
        }

        @objc private func handleDeleteOpenAppItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenApps.first(where: { $0.id == actionID }) else {
                return
            }
            onDeleteOpenApp(action)
        }

        @objc private func handleDeleteOpenShortcutItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenShortcuts.first(where: { $0.id == actionID }) else {
                return
            }
            onDeleteOpenShortcut(action)
        }

        @objc private func handleChangeOpenAppIconItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenApps.first(where: { $0.id == actionID }) else {
                return
            }
            onChangeOpenAppIcon(action)
        }

        @objc private func handleChangeOpenShortcutIconItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenShortcuts.first(where: { $0.id == actionID }) else {
                return
            }
            onChangeOpenShortcutIcon(action)
        }

        @objc private func handleResetOpenAppIconItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenApps.first(where: { $0.id == actionID }) else {
                return
            }
            onResetOpenAppIcon(action)
        }

        @objc private func handleResetOpenShortcutIconItem(_ sender: NSMenuItem) {
            guard let rawID = sender.representedObject as? String,
                  let actionID = UUID(uuidString: rawID),
                  let action = store.workingLayout.customOpenShortcuts.first(where: { $0.id == actionID }) else {
                return
            }
            onResetOpenShortcutIcon(action)
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

enum ToolbarContextMenuHitTesting {
    private static let toolbarMarkers = [
        "NSToolbar",
        "_NSToolbar",
        "ToolbarButton",
        "NSToolbarItemViewer",
    ]

    static func isToolbarClick(_ event: NSEvent, in window: NSWindow) -> Bool {
        if isWindowControlClick(event, in: window) { return false }
        // 搜索框 / 路径栏等可编辑文本：放行系统「拷贝 / 粘贴…」菜单，勿抢成「自定义工具栏」。
        if isEditableTextClick(event, in: window) { return false }
        if window.toolbar?.isVisible == false { return false }

        if let hitView = hitView(at: event.locationInWindow, in: window),
           isInsideToolbar(hitView) {
            return true
        }
        return isInTitlebarToolbarRegion(event, in: window)
    }

    /// 点在可编辑 NSTextField / field editor 上（含顶栏搜索框）。
    static func isEditableTextClick(_ event: NSEvent, in window: NSWindow) -> Bool {
        if BarTextFieldFocusRegistry.isClickInside(.search, event: event) { return true }
        if BarTextFieldFocusRegistry.isClickInside(.path, event: event) { return true }
        guard let hitView = hitView(at: event.locationInWindow, in: window) else { return false }
        return isInsideEditableText(hitView)
    }

    static func isInsideEditableText(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let node = current {
            if let textField = node as? NSTextField, textField.isEditable {
                return true
            }
            if let textView = node as? NSTextView, textView.isEditable {
                return true
            }
            // 正在编辑时 hitTest 常落到 field editor（NSText）。
            if node is NSText {
                return true
            }
            current = node.superview
        }
        return false
    }

    static func hitView(at locationInWindow: NSPoint, in window: NSWindow) -> NSView? {
        guard let root = window.contentView?.superview else { return nil }
        let point = root.convert(locationInWindow, from: nil)
        return root.hitTest(point)
    }

    static func toolbarItemID(at locationInWindow: NSPoint, in window: NSWindow) -> String? {
        if let itemID = ToolbarItemFrameRegistry.shared.itemID(at: locationInWindow) {
            return itemID
        }

        guard let hitView = hitView(at: locationInWindow, in: window) else { return nil }
        return accessibilityToolbarItemID(startingAt: hitView)
    }

    private static func accessibilityToolbarItemID(startingAt view: NSView) -> String? {
        if let itemID = itemID(from: view.accessibilityIdentifier()) {
            return itemID
        }

        var current: NSView? = view.superview
        while let node = current {
            if let itemID = itemID(from: node.accessibilityIdentifier()) {
                return itemID
            }
            current = node.superview
        }

        return nil
    }

    private static func itemID(from accessibilityIdentifier: String?) -> String? {
        guard let accessibilityIdentifier else { return nil }
        return ToolbarItemIdentity.itemID(fromAccessibilityIdentifier: accessibilityIdentifier)
    }

    private static func isInsideToolbar(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let node = current {
            let name = String(describing: type(of: node))
            if toolbarMarkers.contains(where: { name.contains($0) }) {
                return true
            }
            if name.contains("_SwiftUI"), ancestorContainsToolbarMarker(from: node) {
                return true
            }
            current = node.superview
        }
        return false
    }

    private static func ancestorContainsToolbarMarker(from view: NSView) -> Bool {
        var current: NSView? = view
        while let node = current {
            let name = String(describing: type(of: node))
            if toolbarMarkers.contains(where: { name.contains($0) }) {
                return true
            }
            current = node.superview
        }
        return false
    }

    private static func isWindowControlClick(_ event: NSEvent, in window: NSWindow) -> Bool {
        let location = event.locationInWindow
        for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(kind) else { continue }
            let point = button.convert(location, from: nil)
            if button.bounds.contains(point) {
                return true
            }
        }
        return false
    }

    private static func isInTitlebarToolbarRegion(_ event: NSEvent, in window: NSWindow) -> Bool {
        // 用系统 contentLayoutRect 划分标题栏/工具栏与内容区，勿用硬编码顶栏高度：
        // 否则右侧标签栏（贴在内容区顶部）会被误判为工具栏，先弹出「自定义工具栏」。
        isLocationInTitlebarToolbarRegion(
            locationInWindow: event.locationInWindow,
            contentLayoutRect: window.contentLayoutRect
        )
    }

    /// 纯几何判定（可单测）：仅当点击在内容布局矩形之上，且避开红绿灯时，才算标题栏工具栏区。
    static func isLocationInTitlebarToolbarRegion(
        locationInWindow: NSPoint,
        contentLayoutRect: NSRect,
        trafficLightsReservedWidth: CGFloat = 78
    ) -> Bool {
        guard locationInWindow.y > contentLayoutRect.maxY else { return false }
        guard locationInWindow.x >= trafficLightsReservedWidth else { return false }
        return true
    }
}

final class AnchorView: NSView {
    var onWindowChange: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?()
    }
}
