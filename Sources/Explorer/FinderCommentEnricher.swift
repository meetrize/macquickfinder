import Foundation
import FileList

/// 在目录列举之后按需补齐 Finder 注释，避免热路径上的 MDItem/xattr。
enum FinderCommentEnricher {
    /// 批量读取注释；键同时写入 raw / standardized / canonical，避免路径形态不一致漏匹配。
    static func loadComments(for urls: [URL]) async -> [String: String] {
        guard !urls.isEmpty else { return [:] }
        return await Task.detached(priority: .utility) {
            var result: [String: String] = [:]
            result.reserveCapacity(urls.count * 3)
            for url in urls {
                try? Task.checkCancellation()
                let comment = FileItem.finderComment(for: url)
                guard !comment.isEmpty else { continue }
                let path = url.path
                result[path] = comment
                result[DirectoryListingPathNormalization.nfcStandardized(path)] = comment
                result[DirectoryListingPathNormalization.canonicalPath(path)] = comment
            }
            return result
        }.value
    }

    static func enrich(_ items: [FileItem], with commentsByPath: [String: String]) -> [FileItem] {
        guard !commentsByPath.isEmpty else { return items }
        return items.map { item in
            let comment = commentsByPath[item.id]
                ?? commentsByPath[DirectoryListingPathNormalization.nfcStandardized(item.id)]
                ?? commentsByPath[DirectoryListingPathNormalization.canonicalPath(item.id)]
            guard let comment, comment != item.finderComment else {
                return item
            }
            return item.withFinderComment(comment)
        }
    }
}
