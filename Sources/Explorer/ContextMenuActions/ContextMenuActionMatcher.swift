import Foundation
import FileList

enum ContextMenuActionMatcher {
    enum Visibility: Equatable {
        case visible
        case disabled
        case hidden
    }

    static func visibility(
        for item: ContextMenuActionItem,
        context: ContextMenuBuildContext
    ) -> Visibility {
        visibility(for: item, surfaces: [context.surface], selectedItems: context.selectedItems)
    }

    /// 行菜单：同时考虑文件/文件夹目标。
    static func visibility(
        for item: ContextMenuActionItem,
        surfaces: Set<ContextMenuSurface>,
        selectedItems: [FileItem]
    ) -> Visibility {
        guard item.enabled else { return .hidden }
        guard !Set(item.targets).isDisjoint(with: surfaces) else { return .hidden }

        if item.actionKind == .separator {
            return .visible
        }

        let selected = selectedItems.filter { !$0.isParentDirectoryEntry }
        let isBlankOnly = surfaces == [.blank]

        if !isBlankOnly {
            if item.targets.contains(.file),
               !item.targets.contains(.folder),
               !selected.contains(where: { !$0.isDirectory }) {
                return applyUnavailable(item.unavailablePolicy)
            }
            if item.targets.contains(.folder),
               !item.targets.contains(.file),
               !selected.contains(where: \.isDirectory) {
                return applyUnavailable(item.unavailablePolicy)
            }
        }

        if !matchesSelectionCount(item.selectionCount, count: selected.count, blank: isBlankOnly) {
            return applyUnavailable(item.unavailablePolicy)
        }

        if !item.extensions.isEmpty, !isBlankOnly {
            let normalized = Set(
                item.extensions.map {
                    $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                }
            )
            let ok = selected.contains { sel in
                let ext = sel.url.pathExtension.lowercased()
                return !ext.isEmpty && normalized.contains(ext)
            }
            if !ok {
                return applyUnavailable(item.unavailablePolicy)
            }
        }

        if let pattern = item.nameRegex?.trimmingCharacters(in: .whitespacesAndNewlines),
           !pattern.isEmpty,
           !isBlankOnly {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                return applyUnavailable(item.unavailablePolicy)
            }
            let anyMatch = selected.contains { sel in
                let name = sel.url.lastPathComponent as NSString
                let range = NSRange(location: 0, length: name.length)
                return regex.firstMatch(in: name as String, options: [], range: range) != nil
            }
            if !anyMatch {
                return applyUnavailable(item.unavailablePolicy)
            }
        }

        return .visible
    }

    static func sortedVisibleItems(
        from items: [ContextMenuActionItem],
        placement: ContextMenuPlacement,
        context: ContextMenuBuildContext
    ) -> [(item: ContextMenuActionItem, enabled: Bool)] {
        sortedVisibleItems(
            from: items,
            placement: placement,
            surfaces: [context.surface],
            selectedItems: context.selectedItems
        )
    }

    static func sortedVisibleItems(
        from items: [ContextMenuActionItem],
        placement: ContextMenuPlacement,
        surfaces: Set<ContextMenuSurface>,
        selectedItems: [FileItem]
    ) -> [(item: ContextMenuActionItem, enabled: Bool)] {
        items
            .filter { $0.placement == placement }
            .sorted { $0.order < $1.order }
            .compactMap { item in
                switch visibility(for: item, surfaces: surfaces, selectedItems: selectedItems) {
                case .hidden:
                    return nil
                case .visible:
                    return (item, true)
                case .disabled:
                    return (item, false)
                }
            }
    }

    private static func applyUnavailable(_ policy: ContextMenuUnavailablePolicy) -> Visibility {
        switch policy {
        case .hide: return .hidden
        case .disable: return .disabled
        }
    }

    private static func matchesSelectionCount(
        _ rule: ContextMenuSelectionCount,
        count: Int,
        blank: Bool
    ) -> Bool {
        if blank { return true }
        switch rule {
        case .exactlyOne: return count == 1
        case .oneOrMore: return count >= 1
        case .twoOrMore: return count >= 2
        }
    }
}
