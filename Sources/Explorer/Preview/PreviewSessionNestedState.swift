import AppKit
import AVFoundation
import Combine
import CoreGraphics
import Foundation
import PDFKit
import SwiftUI

// MARK: - Image toolbar

@MainActor
final class PreviewSessionImageState: ObservableObject {
    @Published var zoomScale: CGFloat = 1.0
    @Published var zoomAction: ImageZoomAction?
    @Published var effectiveZoomPercent: Int = 0
    @Published var rotationQuarterTurns: Int = 0
    @Published var flipHorizontal = false
    @Published var flipVertical = false
    @Published var previewAction: ImagePreviewAction?
    @Published var eyedropperActive = false
    @Published var pickedWebColor: String?
    @Published var resizeTargetSize: CGSize?
    @Published var sourcePixelSize: CGSize = .zero
    /// 解码时使用的最长边像素上限；0 表示已全分辨率或未知。
    @Published var decodedMaxPixelSize: Int = 0
    /// 图片内容区尺寸（点），用于动态降采样预算。
    @Published var displayContainerSize: CGSize = .zero
    @Published var displayScreenScale: CGFloat = 2.0
    @Published var showResizeSheet = false
    /// 是否处于剪裁交互中（矩形为 cropDraftNormalized）。
    @Published var isCropping = false
    /// 剪裁模式中的草稿框（方向变换后的图像归一化坐标，原点左上）。
    @Published var cropDraftNormalized: CGRect?
    /// 已应用、待保存的剪裁框。
    @Published var cropRectNormalized: CGRect?
    @Published var editUndoStack: [ImageEditSnapshot] = []
    @Published var editUndoClearNonce = 0

    var hasEdits: Bool {
        rotationQuarterTurns != 0
            || flipHorizontal
            || flipVertical
            || hasResizeEdit
            || cropRectNormalized != nil
    }

    var hasCropEdit: Bool {
        cropRectNormalized != nil
    }

    var hasResizeEdit: Bool {
        guard let target = resizeTargetSize else { return false }
        let oriented = effectiveOrientedPixelSize
        guard oriented.width > 0, oriented.height > 0 else { return false }
        return Int(target.width.rounded()) != Int(oriented.width.rounded())
            || Int(target.height.rounded()) != Int(oriented.height.rounded())
    }

    var effectiveOrientedPixelSize: CGSize {
        let source = sourcePixelSize
        guard source.width > 0, source.height > 0 else { return .zero }
        let turns = ((rotationQuarterTurns % 4) + 4) % 4
        if turns % 2 != 0 {
            return CGSize(width: source.height, height: source.width)
        }
        return source
    }

    var isDisplayResolutionLimited: Bool {
        guard decodedMaxPixelSize > 0 else { return false }
        let sourceMax = Int(max(sourcePixelSize.width, sourcePixelSize.height).rounded())
        guard sourceMax > 0 else { return false }
        return decodedMaxPixelSize < sourceMax
    }

    var resizeDialogSize: (width: Int, height: Int) {
        let oriented = effectiveOrientedPixelSize
        if let target = resizeTargetSize {
            return (
                max(1, Int(target.width.rounded())),
                max(1, Int(target.height.rounded()))
            )
        }
        return (
            max(1, Int(oriented.width.rounded())),
            max(1, Int(oriented.height.rounded()))
        )
    }

    func resetToolbar() {
        zoomScale = 1.0
        zoomAction = nil
        effectiveZoomPercent = 0
        rotationQuarterTurns = 0
        flipHorizontal = false
        flipVertical = false
        previewAction = nil
        eyedropperActive = false
        pickedWebColor = nil
        resizeTargetSize = nil
        clearCropInteractionAndEdit()
        sourcePixelSize = .zero
        decodedMaxPixelSize = 0
        editUndoStack.removeAll()
    }

    func prepareForLoad() {
        zoomScale = 1.0
        zoomAction = nil
        effectiveZoomPercent = 0
        rotationQuarterTurns = 0
        flipHorizontal = false
        flipVertical = false
        previewAction = nil
        eyedropperActive = false
        pickedWebColor = nil
        resizeTargetSize = nil
        clearCropInteractionAndEdit()
        decodedMaxPixelSize = 0
        displayContainerSize = .zero
    }

    func resetViewTransform() {
        performEdit {
            zoomScale = 1.0
            zoomAction = .fit
            rotationQuarterTurns = 0
            flipHorizontal = false
            flipVertical = false
            resizeTargetSize = nil
            clearCropInteractionAndEdit()
        }
    }

    func clearCropInteractionAndEdit() {
        isCropping = false
        cropDraftNormalized = nil
        cropRectNormalized = nil
    }

    func beginCropping() {
        eyedropperActive = false
        isCropping = true
        cropDraftNormalized = ImagePreviewTransformApplier.clampedNormalizedCropRect(
            cropRectNormalized ?? CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        )
    }

    func applyCropDraft() {
        guard isCropping, let draft = cropDraftNormalized else { return }
        performEdit {
            cropRectNormalized = ImagePreviewTransformApplier.clampedNormalizedCropRect(draft)
            isCropping = false
            cropDraftNormalized = nil
            // 剪裁与尺寸调整叠加语义复杂；MVP 应用剪裁时清掉 resize。
            resizeTargetSize = nil
        }
    }

    func pushEditUndoSnapshot() {
        editUndoStack.append(
            ImageEditSnapshot(
                rotationQuarterTurns: rotationQuarterTurns,
                flipHorizontal: flipHorizontal,
                flipVertical: flipVertical,
                resizeTargetSize: resizeTargetSize,
                zoomScale: zoomScale,
                cropRectNormalized: cropRectNormalized
            )
        )
        if editUndoStack.count > 100 {
            editUndoStack.removeFirst(editUndoStack.count - 100)
        }
    }

    func performEdit(_ action: () -> Void) {
        pushEditUndoSnapshot()
        action()
    }

    func undoLastEdit() {
        guard let snapshot = editUndoStack.popLast() else { return }
        rotationQuarterTurns = snapshot.rotationQuarterTurns
        flipHorizontal = snapshot.flipHorizontal
        flipVertical = snapshot.flipVertical
        resizeTargetSize = snapshot.resizeTargetSize
        zoomScale = snapshot.zoomScale
        cropRectNormalized = snapshot.cropRectNormalized
        isCropping = false
        cropDraftNormalized = nil
    }

    func clearEditUndoStack() {
        editUndoStack.removeAll()
    }
}

// MARK: - PDF toolbar

@MainActor
final class PreviewSessionPDFState: ObservableObject {
    @Published var currentPage = 0
    @Published var pageCount = 0
    @Published var scalePercent = 0
    @Published var navigateAction: PDFNavigationAction?
    @Published var pageInput = ""

    func resetToolbar() {
        currentPage = 0
        pageCount = 0
        scalePercent = 0
        navigateAction = nil
        pageInput = ""
    }
}

// MARK: - Text / Markdown / HTML toolbar

@MainActor
final class PreviewSessionTextState: ObservableObject {
    @Published var wrapEnabled = false
    @Published var previewAction: TextPreviewAction?
    @Published var searchQuery = ""
    @Published var searchNextToken: UInt = 0
    @Published var searchPrevToken: UInt = 0
    @Published var searchMatchCount = 0
    @Published var searchCurrentIndex = 0
    @Published var contentSearchJumpLine: Int?
    /// 匹配在目标行内的 UTF-16 列偏移（与 `ContentSearchMatch.matchStartUTF16` 一致）。
    @Published var contentSearchJumpColumnUTF16: Int = 0
    @Published var contentSearchJumpToken: UInt = 0
    @Published var markdownMode: MarkdownDisplayMode = .preview
    @Published var markdownPreviewScale: CGFloat = 1.0
    @Published var markdownSourceFontSize: CGFloat = 13
    /// Markdown 预览目录提纲侧栏是否展开。
    @Published var markdownOutlineVisible = false
    @Published var htmlMode: HtmlDisplayMode = .preview
    @Published var displayMode: PreviewTextDisplayMode = .viewing
    @Published var originalContent = ""
    @Published var liveEditContent = ""
    @Published var hasUnsavedChanges = false

    var isEditing: Bool {
        displayMode == .editing
    }

    func resetToolbar() {
        wrapEnabled = false
        previewAction = nil
        searchQuery = ""
        searchNextToken = 0
        searchPrevToken = 0
        searchMatchCount = 0
        searchCurrentIndex = 0
        contentSearchJumpLine = nil
        contentSearchJumpColumnUTF16 = 0
        contentSearchJumpToken = 0
        markdownMode = .preview
        markdownPreviewScale = 1.0
        markdownSourceFontSize = 13
        markdownOutlineVisible = false
        htmlMode = .preview
        resetEditState()
    }

    func resetEditState() {
        displayMode = .viewing
        originalContent = ""
        liveEditContent = ""
        hasUnsavedChanges = false
    }

    func findNextSearchMatch() {
        searchNextToken &+= 1
    }

    func findPreviousSearchMatch() {
        searchPrevToken &+= 1
    }

    func clearSearchQuery() {
        searchQuery = ""
    }
}

// MARK: - Media toolbar

@MainActor
final class PreviewSessionMediaState: ObservableObject {
    @Published var controlAction: MediaControlAction?
    @Published var isPlaying = false
    @Published var isMuted = false

    func resetToolbar() {
        controlAction = nil
        isPlaying = false
        isMuted = false
    }
}

// MARK: - Office toolbar

@MainActor
final class PreviewSessionOfficeState: ObservableObject {
    @Published var reloadToken = 0
    @Published var zoomScale: CGFloat = 1.0
    @Published var currentPage = 0
    @Published var pageCount = 0
    @Published var navigateAction: OfficePreviewNavigateAction?
    @Published var navigateRevision: UInt = 0
    @Published var panMode = false
    @Published var spreadsheetMode: SpreadsheetDisplayMode = .text
    @Published var wordDocumentMode: WordDocumentDisplayMode = .text
    /// Word 纯文本 ↔ 格式化切换进行中：工具栏切换钮显示转圈，就绪后清除。
    @Published var isWordDocumentModeSwitching = false

    func resetToolbar() {
        reloadToken = 0
        zoomScale = 1.0
        currentPage = 0
        pageCount = 0
        navigateAction = nil
        navigateRevision = 0
        panMode = false
        spreadsheetMode = .text
        wordDocumentMode = .text
        isWordDocumentModeSwitching = false
    }

    func sendNavigate(_ action: OfficePreviewNavigateAction) {
        navigateAction = action
        navigateRevision &+= 1
    }
}

// MARK: - EPUB toolbar

@MainActor
final class PreviewSessionEpubState: ObservableObject {
    @Published var currentChapterIndex = 0

    func resetToolbar() {
        currentChapterIndex = 0
    }

    func prepareForLoad() {
        currentChapterIndex = 0
    }

    func clampChapterIndex(chapterCount: Int) {
        guard chapterCount > 0 else {
            currentChapterIndex = 0
            return
        }
        currentChapterIndex = min(max(currentChapterIndex, 0), chapterCount - 1)
    }

    func showPreviousChapter() {
        guard currentChapterIndex > 0 else { return }
        currentChapterIndex -= 1
    }

    func showNextChapter(chapterCount: Int) {
        guard chapterCount > 0, currentChapterIndex < chapterCount - 1 else { return }
        currentChapterIndex += 1
    }

    func selectChapter(at index: Int, chapterCount: Int) {
        guard chapterCount > 0 else {
            currentChapterIndex = 0
            return
        }
        currentChapterIndex = min(max(index, 0), chapterCount - 1)
    }
}

// MARK: - Archive toolbar

@MainActor
final class PreviewSessionArchiveState: ObservableObject {
    @Published var reloadToken = 0
    @Published var copyAction: ArchivePreviewAction?
    @Published var extractAction: ArchivePreviewAction?
    @Published var selectedEntryPaths: Set<String> = []
    @Published var expandedDirectoryPaths: Set<String> = []
    @Published var isLoadingMore = false
    var listingGeneration = 0

    func resetToolbar() {
        reloadToken = 0
        copyAction = nil
        extractAction = nil
        selectedEntryPaths = []
        expandedDirectoryPaths = []
        isLoadingMore = false
        listingGeneration = 0
    }

    func prepareForLoad() {
        copyAction = nil
        extractAction = nil
        selectedEntryPaths = []
        expandedDirectoryPaths = []
        isLoadingMore = false
        listingGeneration &+= 1
    }
}

// MARK: - 3D model toolbar

@MainActor
final class PreviewSessionModel3DState: ObservableObject {
    enum DisplayMode: Equatable {
        case solid
        case wireframe
    }

    enum CameraAction: Equatable {
        case zoomIn
        case zoomOut
        case rotateLeft
        case rotateRight
        case rotateUp
        case rotateDown
    }

    @Published var displayMode: DisplayMode = .solid
    @Published private(set) var fitFrameToken: UInt = 0
    @Published private(set) var cameraActionToken: UInt = 0
    private(set) var pendingCameraAction: CameraAction?

    func requestFitFrame() {
        fitFrameToken &+= 1
    }

    func sendCameraAction(_ action: CameraAction) {
        pendingCameraAction = action
        cameraActionToken &+= 1
    }

    func toggleWireframe() {
        displayMode = displayMode == .solid ? .wireframe : .solid
    }

    func resetToolbar() {
        displayMode = .solid
        fitFrameToken = 0
        cameraActionToken = 0
        pendingCameraAction = nil
    }

    func prepareForLoad() {
        resetToolbar()
    }
}

// MARK: - Loaded content

@MainActor
final class PreviewSessionContentState: ObservableObject {
    @Published var loadPhase: PreviewLoadPhase = .idle
    @Published var textContent = ""
    @Published var image: NSImage?
    @Published var pdfDocument: PDFDocument?
    @Published var mediaPlayer: AVPlayer?
    @Published var officeURL: URL?
    @Published var officeRichText: NSAttributedString?
    @Published var archiveEntries: [ArchiveEntryPreview] = []
    @Published var archiveTruncated = false
    @Published var epubPackage: EpubPreviewPackage?
    @Published var emlContent: EmlPreviewContent?
    @Published var fontContent: FontPreviewContent?
    @Published var model3DContent: Model3DPreviewContent?
    @Published var imageSaveErrorMessage: String?
    @Published var textSaveErrorMessage: String?

    var isLoading: Bool {
        if case .loading = loadPhase { return true }
        return false
    }

    var errorMessage: String? {
        if case .failed(let message) = loadPhase { return message }
        return nil
    }

    var isImagePreview: Bool {
        image != nil && !isLoading && errorMessage == nil
    }

    func clear() {
        textContent = ""
        image = nil
        pdfDocument = nil
        mediaPlayer?.pause()
        mediaPlayer = nil
        officeURL = nil
        officeRichText = nil
        archiveEntries = []
        archiveTruncated = false
        EpubPreviewLoader.cleanup(extractedRoot: epubPackage?.extractedRoot)
        epubPackage = nil
        emlContent = nil
        clearFontPreviewRegistration()
        model3DContent = nil
    }

    private func clearFontPreviewRegistration() {
        if let fontContent {
            FontPreviewLoader.unregisterFontForPreview(at: fontContent.sourceURL)
        }
        fontContent = nil
    }
}

// MARK: - Child observation

extension PreviewSession {
    func observeNestedState<T: ObservableObject>(_ child: T, storage: inout Set<AnyCancellable>) {
        // 异步转发，避免在 onAppear / onChange 等视图更新周期内同步 objectWillChange
        // 触发 “Publishing changes from within view updates” 并丢失刷新。
        child.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.suppressNestedObjectWillChange else { return }
                self.objectWillChange.send()
            }
            .store(in: &storage)
    }
}
