import Foundation
import FileList

struct FileContextActions {
    var open: (FileItem) -> Void = { _ in }
    /// 打开/聚焦右侧预览面板并预览该项（不进入独立窗）。
    var preview: (FileItem) -> Void = { _ in }
    var openInDetachedPreview: (FileItem) -> Void = { _ in }
    var canOpenInDetachedPreview: (FileItem) -> Bool = { _ in false }
    var openWith: (FileItem) -> Void = { _ in }
    var openWithApplication: ([FileItem], URL) -> Void = { _, _ in }
    var cut: ([FileItem]) -> Void = { _ in }
    var copy: ([FileItem]) -> Void = { _ in }
    var copyFilename: (FileItem) -> Void = { _ in }
    var copyPaths: ([FileItem]) -> Void = { _ in }
    var delete: ([FileItem]) -> Void = { _ in }
    var rename: (FileItem) -> Void = { _ in }
    var showInfo: ([FileItem]) -> Void = { _ in }
    var showFinderInfo: ([FileItem]) -> Void = { _ in }
    var canPaste: (String) -> Bool = { _ in false }
    var paste: (String) -> Void = { _ in }
    var isFavorited: (FileItem) -> Bool = { _ in false }
    var addToFavorites: (FileItem) -> Void = { _ in }
    var isInTrash: Bool = false
    var canEmptyTrash: Bool = false
    var emptyTrash: () -> Void = {}
    var putBack: ([FileItem]) -> Void = { _ in }
    var deleteImmediately: ([FileItem]) -> Void = { _ in }
    var openTerminal: (FileItem) -> Void = { _ in }
    var openInNewWindow: (FileItem) -> Void = { _ in }
    var showRefresh = false
    var refresh: () -> Void = {}
    var compress: ([FileItem]) -> Void = { _ in }
    var extractHere: ([FileItem]) -> Void = { _ in }
    var extractTo: ([FileItem]) -> Void = { _ in }
    var extractToDownloads: ([FileItem]) -> Void = { _ in }
    /// 按需计算选中目录大小，并写入大小列覆盖层。
    var calculateFolderSizes: ([FileItem]) -> Void = { _ in }
    /// 将选中项加入 AI 对话引用（打开/聚焦 AI 面板）。
    var addToAIChat: ([FileItem]) -> Void = { _ in }
    /// 恰好 2 项时：AI 对比差异。
    var aiCompare: ([FileItem]) -> Void = { _ in }
    /// 单目录 / 当前目录：智能整理建议。
    var aiOrganize: (FileItem) -> Void = { _ in }
}



