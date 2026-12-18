import Foundation

/// Markdown 预览目录提纲条目（由 WKWebView 解析标题后回传）。
struct MarkdownOutlineEntry: Identifiable, Equatable, Hashable {
    /// SwiftUI ForEach 用的唯一标识。
    let id: String
    /// 页面内标题元素 id，用于滚动跳转。
    let headingID: String
    let level: Int
    let title: String
}
