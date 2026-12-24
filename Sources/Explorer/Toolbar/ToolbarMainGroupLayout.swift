import SwiftUI

enum ToolbarMainGroup: Int, CaseIterable {
    case panelToggles
    case fileActions
    case windows
    case panels
    case viewModes
    case utilities
    case customApps

    static func index(for entry: ToolbarVisibleEntry) -> Int? {
        switch entry.kind {
        case .openApp, .openShortcut:
            return ToolbarMainGroup.customApps.rawValue
        case .builtin:
            guard let builtin = ToolbarBuiltinID(rawValue: entry.id) else { return nil }
            return Self.index(for: builtin)
        }
    }

    static func index(for builtin: ToolbarBuiltinID) -> Int? {
        switch builtin {
        case .leftPanel, .rightPanel:
            return ToolbarMainGroup.panelToggles.rawValue
        case .newFile, .newFolder, .delete:
            return ToolbarMainGroup.fileActions.rawValue
        case .newWindow:
            return ToolbarMainGroup.windows.rawValue
        case .preview, .snippets, .git, .outputPanel, .aiPanel:
            return ToolbarMainGroup.panels.rawValue
        case .listView, .thumbnailView, .dualPane:
            return ToolbarMainGroup.viewModes.rawValue
        case .recordOperations, .toggleHiddenFiles, .sortMenu, .browseSettingsMenu:
            return ToolbarMainGroup.utilities.rawValue
        case .thumbnailSizeSlider:
            return nil
        }
    }

    static func groupedEntries(_ entries: [ToolbarVisibleEntry]) -> [[ToolbarVisibleEntry]] {
        var buckets = Array(repeating: [(originalIndex: Int, entry: ToolbarVisibleEntry)](), count: ToolbarMainGroup.allCases.count)
        for (originalIndex, entry) in entries.enumerated() {
            guard let bucketIndex = Self.index(for: entry) else { continue }
            buckets[bucketIndex].append((originalIndex, entry))
        }
        return buckets.compactMap { bucket in
            guard !bucket.isEmpty else { return nil }
            return bucket
                .sorted { lhs, rhs in
                    let leftRank = sortRank(for: lhs.entry)
                    let rightRank = sortRank(for: rhs.entry)
                    if leftRank != rightRank { return leftRank < rightRank }
                    return lhs.originalIndex < rhs.originalIndex
                }
                .map(\.entry)
        }
    }

    private static let canonicalBuiltinOrder: [ToolbarBuiltinID] = [
        .leftPanel,
        .rightPanel,
        .newFile,
        .newFolder,
        .delete,
        .newWindow,
        .preview,
        .snippets,
        .git,
        .outputPanel,
        .aiPanel,
        .listView,
        .thumbnailView,
        .dualPane,
        .recordOperations,
        .toggleHiddenFiles,
        .sortMenu,
        .browseSettingsMenu,
    ]

    static func sortedEntries(_ entries: [ToolbarVisibleEntry]) -> [ToolbarVisibleEntry] {
        entries
            .enumerated()
            .sorted { lhs, rhs in
                let leftRank = sortRank(for: lhs.element)
                let rightRank = sortRank(for: rhs.element)
                if leftRank != rightRank { return leftRank < rightRank }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func sortRank(for entry: ToolbarVisibleEntry) -> Int {
        switch entry.kind {
        case .openApp, .openShortcut:
            return canonicalBuiltinOrder.count
        case .builtin:
            guard let builtin = ToolbarBuiltinID(rawValue: entry.id),
                  let index = canonicalBuiltinOrder.firstIndex(of: builtin) else {
                return Int.max
            }
            return index
        }
    }
}

struct ToolbarGroupDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.35))
            .frame(width: 1, height: ExplorerToolbarMetrics.iconHitSize - 4)
    }
}
