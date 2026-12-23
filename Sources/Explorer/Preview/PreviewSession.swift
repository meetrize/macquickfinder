import AppKit
import AVFoundation
import Combine
import CoreGraphics
import Foundation
import PDFKit

/// 单个文件预览会话：按类型分组的嵌套状态 + 浏览上下文。
@MainActor
final class PreviewSession: ObservableObject, Identifiable {
    let id: PreviewSessionID
    let hostWindowID: UUID
    /// 内联会话按栏隔离；分离窗口会话仍保留来源栏，便于对账。
    let paneID: ExplorerPaneID
    /// 内联预览复用同一会话切换文件时会更新（避免每次选中拆建整棵预览树）。
    @Published var file: FileItem

    @Published var location: PreviewSessionLocation = .inline
    @Published var folderInlineChild: FileItem?
    /// 内容搜索跳转世代：挂在 session 自身（非嵌套 ObservableObject），保证同文件再次点击时 SwiftUI 一定会刷新预览。
    @Published var contentSearchJumpEpoch: UInt = 0

    var image = PreviewSessionImageState()
    var pdf = PreviewSessionPDFState()
    var text = PreviewSessionTextState()
    var media = PreviewSessionMediaState()
    var office = PreviewSessionOfficeState()
    var epub = PreviewSessionEpubState()
    var archive = PreviewSessionArchiveState()
    var model3D = PreviewSessionModel3DState()
    var content = PreviewSessionContentState()

    /// 独立窗口内目录浏览上下文；弹出时附加，收回时清除。
    @Published var browseContext: PreviewBrowserContext?
    /// 独立窗口底部胶片条是否展开（弹出时默认展开，收回侧栏后重置）。
    @Published var isBrowserStripExpanded = false
    /// 外部直接打开的图片预览不支持收回侧栏。
    var allowsDockBack = true
    /// 外部打开 / 用户缩放窗口时，图片区随窗口弹性缩放（工具栏与胶片条保持完整可见）。
    var adaptImageToWindowOnResize = false

    var loadTask: Task<Void, Never>?
    var imageResolutionUpgradeTask: Task<Void, Never>?
    /// Word 格式化懒加载（EWP-05）；与主 `loadTask` 分离，便于切回 text 时单独取消。
    var wordFormattedLoadTask: Task<Void, Never>?
    /// 当前 `content` 所对应的文件 ID；用于避免同一文件重复整页重载。
    @Published var contentLoadedItemID: String?
    /// 已同步落过「无法预览」的文件 ID，避免 FileContentView 再跑一遍加载任务。
    var lastAppliedUnavailableItemID: String?
    /// 标签切走时释放了解码内容；切回后需重新 `beginLoadTask`。
    var needsReloadAfterTabSuspend = false
    private var browseContextCancellable: AnyCancellable?
    private var nestedStateCancellables = Set<AnyCancellable>()
    /// `clearLoadedContent` 批量写嵌套状态时抑制逐字段转发，只发一次 session 级刷新。
    var suppressNestedObjectWillChange = false
    let browseContentPrefetcher = PreviewBrowserContentPrefetcher()

    var isLoading: Bool { content.isLoading }
    var errorMessage: String? { content.errorMessage }
    var isImagePreview: Bool { content.isImagePreview }

    init(
        id: PreviewSessionID = PreviewSessionID(),
        hostWindowID: UUID,
        paneID: ExplorerPaneID = .primary,
        file: FileItem,
        folderInlineChild: FileItem? = nil
    ) {
        self.id = id
        self.hostWindowID = hostWindowID
        self.paneID = paneID
        self.file = file
        self.folderInlineChild = folderInlineChild
        observeNestedStates()
    }

    private func observeNestedStates() {
        observeNestedState(image, storage: &nestedStateCancellables)
        observeNestedState(pdf, storage: &nestedStateCancellables)
        observeNestedState(text, storage: &nestedStateCancellables)
        observeNestedState(media, storage: &nestedStateCancellables)
        observeNestedState(office, storage: &nestedStateCancellables)
        observeNestedState(epub, storage: &nestedStateCancellables)
        observeNestedState(archive, storage: &nestedStateCancellables)
        observeNestedState(model3D, storage: &nestedStateCancellables)
        observeNestedState(content, storage: &nestedStateCancellables)
    }

    var previewContentItem: FileItem? {
        folderInlineChild ?? file
    }

    /// 当前应加载/展示的文件：浏览模式下为 context 当前项，否则为侧栏预览项。
    var browseTarget: FileItem {
        if let browseContext {
            return browseContext.currentItem
        }
        return previewContentItem ?? file
    }

    var isShowingFolderChildPreview: Bool {
        folderInlineChild != nil
    }

    var toolbarFileItem: FileItem? {
        let item = browseTarget
        guard !item.isDirectory else { return nil }
        return item
    }

    /// 切换预览文件或文件夹内联子项时重置工具栏控件。
    func resetControls() {
        PreviewSessionStateReset.resetAllToolbarControls(on: self)
    }

    /// 内联面板切换选中文件：保留会话对象，仅换目标；加载由 `FileContentView.task` 触发。
    func replaceInlineFile(_ newFile: FileItem) {
        let sameID = file.id == newFile.id
        folderInlineChild = nil
        file = newFile
        needsReloadAfterTabSuspend = false
        if sameID { return }
        cancelLoad()
        // 无法预览：同步落「无法预览」态，不走 loading / 防抖空等。
        if PreviewLoadDispatch.isUnavailablePreview(file: newFile, htmlPreviewMode: text.htmlMode) {
            commitUnavailablePreview(expectedItemID: newFile.id)
            return
        }
        // 立刻卸掉上一份大图/PDF/文本，避免连点时主线程仍在绘制旧预览。
        showPendingReloadPlaceholder()
    }

    /// 预览目标尚未提交（防抖中）时也可先卸内容，把主线程还给列表点选。
    func showPendingReloadPlaceholder() {
        cancelLoad()
        clearLoadedContent()
        content.loadPhase = .loading
    }

    /// 同步标记为无法预览（`loadPhase = .loaded` 且无内容 → 显示 CustomPreviewUnavailableView）。
    func commitUnavailablePreview(expectedItemID: String) {
        cancelLoad()
        clearLoadedContent()
        content.loadPhase = .loaded
        contentLoadedItemID = expectedItemID
        lastAppliedUnavailableItemID = expectedItemID
    }

    func cancelLoad() {
        let hadActiveTask = loadTask != nil || wordFormattedLoadTask != nil
        loadTask?.cancel()
        loadTask = nil
        imageResolutionUpgradeTask?.cancel()
        imageResolutionUpgradeTask = nil
        wordFormattedLoadTask?.cancel()
        wordFormattedLoadTask = nil
        content.mediaPlayer?.pause()
        if hadActiveTask, case .loading = content.loadPhase {
            content.loadPhase = .idle
        }
    }

    func attachBrowserContext(_ context: PreviewBrowserContext) {
        browseContextCancellable?.cancel()
        browseContext = context
        browseContextCancellable = context.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
        scheduleBrowseContentPrefetch(
            settleDelayMilliseconds: PreviewBrowserStripMetrics.contentPrefetchImmediateDelay
        )
    }

    func clearBrowserContext() {
        browseContextCancellable?.cancel()
        browseContextCancellable = nil
        browseContext = nil
        isBrowserStripExpanded = false
        browseContentPrefetcher.cancel()
    }

    func scheduleBrowseContentPrefetch(
        settleDelayMilliseconds: UInt64 = PreviewBrowserStripMetrics.contentPrefetchSettleMilliseconds
    ) {
        guard let browseContext else { return }
        guard !DirectorySizeVolumeFilter.isNetworkVolume(path: browseContext.directoryPath) else {
            browseContentPrefetcher.cancel()
            return
        }
        browseContentPrefetcher.schedulePrefetch(
            items: browseContext.orderedItems,
            centerIndex: browseContext.currentIndex,
            settleDelayMilliseconds: settleDelayMilliseconds
        )
    }

    @discardableResult
    func switchBrowseTarget(to item: FileItem) -> Bool {
        guard let browseContext else { return false }
        guard let index = browseContext.orderedItems.firstIndex(where: { $0.id == item.id }) else { return false }
        guard browseContext.currentIndex != index else { return false }
        browseContext.select(index: index)
        return true
    }

    @discardableResult
    func browsePrevious() -> Bool {
        browseContext?.selectPrevious() ?? false
    }

    @discardableResult
    func browseNext() -> Bool {
        browseContext?.selectNext() ?? false
    }

    deinit {
        browseContextCancellable?.cancel()
        loadTask?.cancel()
        imageResolutionUpgradeTask?.cancel()
    }
}
