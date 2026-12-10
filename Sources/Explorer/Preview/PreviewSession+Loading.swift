import AppKit
import AVFoundation
import FileList
import Foundation
import PDFKit

extension PreviewSession {
    func prepareForLoad() {
        content.imageSaveErrorMessage = nil
        clearLoadedContent()
        content.loadPhase = .loading
        PreviewSessionStateReset.prepareToolbarForLoad(on: self)
    }

    func beginLoadTask(customPreviewRevision: Int) {
        cancelLoad()
        let target = browseTarget
        if PreviewLoadDispatch.isUnavailablePreview(file: target, htmlPreviewMode: text.htmlMode) {
            commitUnavailablePreview(expectedItemID: target.id)
            return
        }
        let revision = customPreviewRevision
        prepareForLoad()
        loadTask = Task {
            await loadContent(customPreviewRevision: revision)
        }
    }

    func clearLoadedContent() {
        suppressNestedObjectWillChange = true
        content.textContent = ""
        content.image = nil
        content.pdfDocument = nil
        content.mediaPlayer?.pause()
        content.mediaPlayer = nil
        content.officeURL = nil
        content.officeRichText = nil
        content.archiveEntries = []
        content.archiveTruncated = false
        EpubPreviewLoader.cleanup(extractedRoot: content.epubPackage?.extractedRoot)
        content.epubPackage = nil
        content.emlContent = nil
        if let font = content.fontContent {
            FontPreviewLoader.unregisterFontForPreview(at: font.sourceURL)
        }
        content.fontContent = nil
        content.model3DContent = nil
        content.loadPhase = .idle
        contentLoadedItemID = nil
        lastAppliedUnavailableItemID = nil
        suppressNestedObjectWillChange = false
        objectWillChange.send()
    }

    /// 列表仍在点选时，推迟把解码结果挂到 SwiftUI，避免下一击高亮被预览上屏堵住。
    func waitUntilFileListPointerIdle() async {
        var spins = 0
        while FileListFocusRegistry.isAnySelectedTabListPointerActive {
            spins += 1
            if spins > 120 { break } // ~2s 兜底，避免异常卡住加载
            try? await Task.sleep(nanoseconds: PreviewBrowserStripMetrics.listPointerIdlePollNanoseconds)
            if Task.isCancelled { return }
        }
        try? await Task.sleep(nanoseconds: PreviewBrowserStripMetrics.listPointerIdleSettleNanoseconds)
    }

    func loadTextContentIfNeeded() async {
        let item = browseTarget
        let url = item.url
        let itemID = item.id

        content.loadPhase = .loading

        do {
            let loadedText = try await PreviewContentLoader.loadText(from: url)
            guard !Task.isCancelled else { return }
            guard browseTarget.id == itemID else { return }
            content.textContent = loadedText
            content.loadPhase = .loaded
            syncTextEditStateAfterLoad()
        } catch {
            guard !Task.isCancelled else { return }
            if error is CancellationError { return }
            guard browseTarget.id == itemID else { return }
            content.loadPhase = .failed(error.localizedDescription)
        }
    }

    func saveEditedImage() async {
        await upgradeImageToFullResolutionIfNeeded()
        let item = browseTarget
        guard let sourceImage = content.image else { return }
        let orientedSize = ImagePreviewTransformApplier.orientedPixelSize(
            of: sourceImage,
            rotationQuarterTurns: image.rotationQuarterTurns
        )
        let hasTransformEdits = image.rotationQuarterTurns != 0 || image.flipHorizontal || image.flipVertical
        let hasResizeEdit: Bool = {
            guard let target = image.resizeTargetSize else { return false }
            return Int(target.width.rounded()) != Int(orientedSize.width.rounded())
                || Int(target.height.rounded()) != Int(orientedSize.height.rounded())
        }()
        let hasCropEdit = image.cropRectNormalized != nil
        guard hasTransformEdits || hasResizeEdit || hasCropEdit else { return }

        let confirmed = await MainActor.run { () -> Bool in
            let alert = NSAlert()
            alert.messageText = L10n.Preview.Toolbar.saveEdits
            alert.informativeText = L10n.Preview.Save.overwriteConfirm(item.name)
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.Action.save)
            alert.addButton(withTitle: L10n.Action.cancel)
            return alert.runModal() == .alertFirstButtonReturn
        }
        guard confirmed else { return }

        let rotation = image.rotationQuarterTurns
        let flipH = image.flipHorizontal
        let flipV = image.flipVertical
        let resizeTarget = image.resizeTargetSize
        let cropRect = image.cropRectNormalized
        let url = item.url
        let itemID = item.id

        let saveResult: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            guard var transformed = ImagePreviewTransformApplier.apply(
                to: sourceImage,
                rotationQuarterTurns: rotation,
                flipHorizontal: flipH,
                flipVertical: flipV
            ) else {
                return .failure(ImagePreviewSaveError.unableToEncode)
            }

            if let cropRect {
                guard let cropped = ImagePreviewTransformApplier.crop(
                    transformed,
                    normalizedRect: cropRect
                ) else {
                    return .failure(ImagePreviewSaveError.unableToEncode)
                }
                transformed = cropped
            }

            if let resizeTarget {
                let baseSize = ImagePreviewTransformApplier.pixelSize(of: transformed)
                let targetWidth = Int(resizeTarget.width.rounded())
                let targetHeight = Int(resizeTarget.height.rounded())
                let baseWidth = Int(baseSize.width.rounded())
                let baseHeight = Int(baseSize.height.rounded())
                if targetWidth != baseWidth || targetHeight != baseHeight {
                    guard let resized = ImagePreviewTransformApplier.resize(
                        transformed,
                        to: CGSize(width: targetWidth, height: targetHeight)
                    ) else {
                        return .failure(ImagePreviewSaveError.unableToEncode)
                    }
                    transformed = resized
                }
            }

            do {
                try ImagePreviewTransformApplier.write(transformed, to: url)
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value

        guard browseTarget.id == itemID else { return }
        switch saveResult {
        case .success:
            image.rotationQuarterTurns = 0
            image.flipHorizontal = false
            image.flipVertical = false
            image.resizeTargetSize = nil
            image.clearCropInteractionAndEdit()
            image.zoomScale = 1.0
            image.zoomAction = .fit
            content.imageSaveErrorMessage = nil
            image.editUndoClearNonce += 1
            GitWorkingTreeRefreshCenter.notifyWorkingTreeMayHaveChanged(at: url.path)
            beginLoadTask(customPreviewRevision: Int(CustomPreviewRuleStore.shared.revision))
        case .failure(let error):
            content.imageSaveErrorMessage = error.localizedDescription
        }
    }

    func scheduleDeferredTextLoad(from url: URL, itemID: String) {
        Task.detached(priority: .utility) { [url, itemID] () async in
            let loadedText = try? await PreviewContentLoader.loadText(from: url)
            await MainActor.run {
                guard self.browseTarget.id == itemID else { return }
                if let loadedText {
                    self.content.textContent = loadedText
                    self.syncTextEditStateAfterLoad()
                }
            }
        }
    }
}
