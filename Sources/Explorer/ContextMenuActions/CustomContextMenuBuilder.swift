import AppKit
import FileList

/// 将用户自定义项按 placement 注入现有 NSMenu。
@MainActor
enum CustomContextMenuBuilder {
    static func append(
        to menu: NSMenu,
        placement: ContextMenuPlacement,
        context: ContextMenuBuildContext
    ) {
        append(
            to: menu,
            placement: placement,
            surfaces: [context.surface],
            selectedItems: context.selectedItems,
            cwd: context.cwd
        )
    }

    static func appendForRow(
        to menu: NSMenu,
        placement: ContextMenuPlacement,
        selectedItems: [FileItem],
        cwd: String
    ) {
        let cleaned = selectedItems.filter { !$0.isParentDirectoryEntry }
        var surfaces = Set<ContextMenuSurface>()
        if cleaned.contains(where: { !$0.isDirectory }) { surfaces.insert(.file) }
        if cleaned.contains(where: \.isDirectory) { surfaces.insert(.folder) }
        if surfaces.isEmpty { surfaces = [.file] }
        append(
            to: menu,
            placement: placement,
            surfaces: surfaces,
            selectedItems: cleaned,
            cwd: cwd
        )
    }

    static func appendForBlank(
        to menu: NSMenu,
        placement: ContextMenuPlacement,
        cwd: String,
        selectedItems: [FileItem] = []
    ) {
        append(
            to: menu,
            placement: placement,
            surfaces: [.blank],
            selectedItems: selectedItems.filter { !$0.isParentDirectoryEntry },
            cwd: cwd
        )
    }

    private static func append(
        to menu: NSMenu,
        placement: ContextMenuPlacement,
        surfaces: Set<ContextMenuSurface>,
        selectedItems: [FileItem],
        cwd: String
    ) {
        ContextMenuActionStore.shared.ensureLoaded()
        let entries = ContextMenuActionMatcher.sortedVisibleItems(
            from: ContextMenuActionStore.shared.items,
            placement: placement,
            surfaces: surfaces,
            selectedItems: selectedItems
        )
        guard !entries.isEmpty else { return }

        if menu.items.last.map({ !$0.isSeparatorItem }) ?? false {
            menu.addItem(.separator())
        }

        let buildContext = ContextMenuBuildContext(
            surface: surfaces.contains(.blank)
                ? .blank
                : (surfaces.contains(.file) ? .file : .folder),
            selectedItems: selectedItems,
            cwd: cwd
        )

        for entry in entries {
            if entry.item.actionKind == .separator {
                menu.addItem(.separator())
                continue
            }
            let menuItem = CallbackMenuItem(
                title: entry.item.title,
                isDestructive: entry.item.actionKind == .moveToPath
                    || entry.item.confirm == .always,
                action: {
                    CustomContextMenuExecutor.perform(entry.item, context: buildContext)
                }
            )
            menuItem.isEnabled = entry.enabled
            menuItem.representedObject = entry.item.id
            if let symbol = entry.item.iconSFSymbol, !symbol.isEmpty {
                menuItem.image = NSImage(
                    systemSymbolName: symbol,
                    accessibilityDescription: entry.item.title
                )
            }
            menu.addItem(menuItem)
        }
    }
}

private final class CallbackMenuItem: NSMenuItem {
    private let callback: () -> Void

    init(
        title: String,
        isDestructive: Bool,
        keyEquivalent: String = "",
        modifierMask: NSEvent.ModifierFlags = [],
        action: @escaping () -> Void
    ) {
        callback = action
        super.init(title: title, action: #selector(performAction), keyEquivalent: keyEquivalent)
        target = self
        if !keyEquivalent.isEmpty {
            keyEquivalentModifierMask = modifierMask
        }
        if isDestructive {
            attributedTitle = NSAttributedString(
                string: title,
                attributes: [.foregroundColor: NSColor.systemRed]
            )
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func performAction() {
        callback()
    }
}
