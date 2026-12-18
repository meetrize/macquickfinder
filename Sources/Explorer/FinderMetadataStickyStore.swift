import Foundation
import FileList

/// 属性窗写入后的注释/标签粘性缓存。
/// 列举热路径不读注释，关窗对账会用空注释盖掉列表；以此为准把已知值合并回 `FileItem` / 行模型。
@MainActor
enum FinderMetadataStickyStore {
    private static var commentsByKey: [String: String] = [:]
    private static var tagsByKey: [String: [String]] = [:]

    static func rememberComment(path: String, comment: String) {
        for key in keys(for: path) {
            commentsByKey[key] = comment
        }
    }

    static func rememberTags(path: String, tags: [String]) {
        for key in keys(for: path) {
            tagsByKey[key] = tags
        }
    }

    static func comment(for path: String) -> String? {
        keys(for: path).lazy.compactMap { commentsByKey[$0] }.first
    }

    static func tags(for path: String) -> [String]? {
        keys(for: path).lazy.compactMap { tagsByKey[$0] }.first
    }

    static func apply(to items: [FileItem]) -> [FileItem] {
        guard !commentsByKey.isEmpty || !tagsByKey.isEmpty else { return items }
        return items.map { item in
            var next = item
            if let comment = comment(for: item.id) {
                next = next.withFinderComment(comment)
            }
            if let tags = tags(for: item.id) {
                next = next.withTags(tags)
            }
            return next
        }
    }

    static func apply(to row: FileListRow) -> FileListRow {
        let path = row.id
        let stickyComment = comment(for: path)
        let stickyTags = tags(for: path)?.joined(separator: ", ")
        guard stickyComment != nil || stickyTags != nil else { return row }
        return row.withFinderMetadata(comment: stickyComment, tagsDisplay: stickyTags)
    }

    static func apply(to rows: [FileListRow]) -> [FileListRow] {
        guard !commentsByKey.isEmpty || !tagsByKey.isEmpty else { return rows }
        return rows.map(apply(to:))
    }

    private static func keys(for path: String) -> [String] {
        let standardized = DirectoryListingPathNormalization.nfcStandardized(path)
        let canonical = DirectoryListingPathNormalization.canonicalPath(path)
            .precomposedStringWithCanonicalMapping
        return Array(Set([path, standardized, canonical].filter { !$0.isEmpty }))
    }
}
