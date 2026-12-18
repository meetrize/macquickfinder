import Foundation

/// 轻量列表变更检测：O(n) 哈希，避免 `map(\.id).joined` 的大字符串分配。
enum FileListListingSignature {
    /// 仅身份（行 id / 数量）：用于判断增删、换目录等结构性变更。
    static func hash(for rows: [FileListRow]) -> Int {
        var hasher = Hasher()
        hasher.combine(rows.count)
        for row in rows {
            hasher.combine(row.id)
        }
        return hasher.finalize()
    }

    /// 含注释/标签等可变展示字段：属性窗补丁后需据此失效「指纹未变」快路径。
    static func contentHash(for rows: [FileListRow]) -> Int {
        var hasher = Hasher()
        hasher.combine(rows.count)
        for row in rows {
            hasher.combine(row.id)
            hasher.combine(row.name)
            hasher.combine(row.comment)
            hasher.combine(row.tagsDisplay)
            hasher.combine(row.sizeDisplay)
            hasher.combine(row.dateDisplay)
        }
        return hasher.finalize()
    }
}
