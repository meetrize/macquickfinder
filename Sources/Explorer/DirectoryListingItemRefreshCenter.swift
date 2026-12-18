import Foundation

extension Notification.Name {
    static let directoryListingItemDidChange = Notification.Name("DirectoryListingItemDidChange")
}

enum DirectoryListingItemRefreshCenter {
    static let pathUserInfoKey = "path"
    /// 为 true 时表示 `commentUserInfoKey` 有效（可为空字符串，表示已清除）。
    static let hasCommentUserInfoKey = "hasComment"
    static let commentUserInfoKey = "comment"
    /// 为 true 时表示 `tagsUserInfoKey` 有效。
    static let hasTagsUserInfoKey = "hasTags"
    static let tagsUserInfoKey = "tags"

    /// 仅提示列表按路径重读该行（不含注释补丁；用于预览保存等内容变更）。
    static func notifyItemDidChange(at url: URL) {
        NotificationCenter.default.post(
            name: .directoryListingItemDidChange,
            object: nil,
            userInfo: [pathUserInfoKey: url.path]
        )
    }

    /// 属性窗等写完 Finder 注释/标签后，携带已知值做内存补丁，列表可即时刷新。
    static func notifyMetadataPatched(
        urls: [URL],
        comment: String? = nil,
        tags: [String]? = nil
    ) {
        guard !urls.isEmpty else { return }
        guard comment != nil || tags != nil else {
            for url in urls {
                notifyItemDidChange(at: url)
            }
            return
        }

        for url in urls {
            var userInfo: [AnyHashable: Any] = [pathUserInfoKey: url.path]
            if let comment {
                userInfo[hasCommentUserInfoKey] = true
                userInfo[commentUserInfoKey] = comment
            }
            if let tags {
                userInfo[hasTagsUserInfoKey] = true
                userInfo[tagsUserInfoKey] = tags
            }
            NotificationCenter.default.post(
                name: .directoryListingItemDidChange,
                object: nil,
                userInfo: userInfo
            )
        }
    }
}
