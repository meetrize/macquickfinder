import Foundation

/// 目录大小与子项数量的合并回填与批量更新。
enum FileListDirectoryMetadataRefresh {
    struct Providers {
        var directorySize: ((String) -> DirectorySizeDisplayInfo)?
        var directoryItemCount: ((String) -> DirectoryItemCountDisplayInfo)?
    }

    static func mergePreservingMetadata(
        incoming: [FileListRow],
        existing: [FileListRow],
        providers: Providers
    ) -> [FileListRow] {
        var existingByID: [String: FileListRow] = [:]
        existingByID.reserveCapacity(existing.count)
        for row in existing {
            existingByID[row.id] = row
            let canonical = DirectoryListingPathNormalization.canonicalPath(row.id)
            existingByID[canonical] = row
        }
        return incoming.map { row in
            let cached = existingByID[row.id]
                ?? existingByID[DirectoryListingPathNormalization.canonicalPath(row.id)]
            var updated = row

            // 注释/标签：列举行常为空；保留表内已有非空值，避免关窗全量 update 冲掉属性窗补丁。
            if let cached {
                if updated.comment.isEmpty, !cached.comment.isEmpty {
                    updated = updated.withFinderMetadata(comment: cached.comment, tagsDisplay: nil)
                }
                if updated.tagsDisplay.isEmpty, !cached.tagsDisplay.isEmpty {
                    updated = updated.withFinderMetadata(comment: nil, tagsDisplay: cached.tagsDisplay)
                }
            }

            guard updated.isDirectory, !updated.isParentDirectoryEntry else { return updated }

            if let directorySize = providers.directorySize {
                let info = directorySize(updated.iconPath)
                if info != .unknown {
                    updated = updated.withDirectorySizeDisplay(info)
                }
            } else if let cached, cached.sizeDisplay != "--" {
                updated = updated.withDirectorySizeDisplay(
                    DirectorySizeDisplayInfo(sortableSize: cached.size, text: cached.sizeDisplay)
                )
            }

            if let directoryItemCount = providers.directoryItemCount,
               !FileListApplicationBundle.isBundle(path: updated.iconPath) {
                let info = directoryItemCount(updated.iconPath)
                if info != .unknown {
                    updated = updated.withChildCountDisplay(info)
                }
            } else if let cached, let childCount = cached.childCountDisplay,
                      !FileListApplicationBundle.isBundle(path: updated.iconPath) {
                updated = updated.withChildCountDisplay(
                    DirectoryItemCountDisplayInfo(count: -1, text: childCount)
                )
            }

            return updated
        }
    }

    static func mergePreservingDirectorySizes(
        incoming: [FileListRow],
        existing: [FileListRow],
        directorySizeDisplay: ((String) -> DirectorySizeDisplayInfo)?
    ) -> [FileListRow] {
        mergePreservingMetadata(
            incoming: incoming,
            existing: existing,
            providers: Providers(directorySize: directorySizeDisplay, directoryItemCount: nil)
        )
    }

    struct ApplyResult {
        var sourceRows: [FileListRow]
        var displayRows: [FileListRow]
        var changed: Bool
    }

    static func applySizeDisplayUpdates(
        sourceRows: [FileListRow],
        displayRows: [FileListRow],
        display: (String) -> DirectorySizeDisplayInfo
    ) -> ApplyResult {
        var changed = false
        let updatedSource = sourceRows.map { row -> FileListRow in
            guard row.isDirectory, !row.isParentDirectoryEntry else { return row }
            let updated = row.withDirectorySizeDisplay(display(row.iconPath))
            if updated != row {
                changed = true
                return updated
            }
            return row
        }
        let updatedDisplay = displayRows.map { row -> FileListRow in
            guard row.isDirectory, !row.isParentDirectoryEntry else { return row }
            let info = display(row.iconPath)
            guard info != .unknown, row.sizeDisplay != info.text else { return row }
            changed = true
            return row.withDirectorySizeDisplay(info)
        }
        return ApplyResult(
            sourceRows: updatedSource,
            displayRows: updatedDisplay,
            changed: changed
        )
    }

    static func applyItemCountDisplayUpdates(
        sourceRows: [FileListRow],
        displayRows: [FileListRow],
        display: (String) -> DirectoryItemCountDisplayInfo
    ) -> ApplyResult {
        var changed = false
        let updatedSource = sourceRows.map { row -> FileListRow in
            guard row.isDirectory, !row.isParentDirectoryEntry else { return row }
            guard !FileListApplicationBundle.isBundle(path: row.iconPath) else { return row }
            let info = display(row.iconPath)
            guard info != .unknown, row.childCountDisplay != info.text else { return row }
            changed = true
            return row.withChildCountDisplay(info)
        }
        let updatedDisplay = displayRows.map { row -> FileListRow in
            guard row.isDirectory, !row.isParentDirectoryEntry else { return row }
            guard !FileListApplicationBundle.isBundle(path: row.iconPath) else { return row }
            let info = display(row.iconPath)
            guard info != .unknown, row.childCountDisplay != info.text else { return row }
            changed = true
            return row.withChildCountDisplay(info)
        }
        return ApplyResult(
            sourceRows: updatedSource,
            displayRows: updatedDisplay,
            changed: changed
        )
    }
}
