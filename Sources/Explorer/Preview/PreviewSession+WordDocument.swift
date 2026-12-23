import AppKit
import FileList
import Foundation

extension PreviewSession {
    /// 切到格式化：docx/doc 直接挂 Quick Look（近即时），不再走 OOXML→RTF。
    /// `officeURL` 在切回纯文本时保留，便于再次切换零等待。
    /// 工具栏转圈由 `office.isWordDocumentModeSwitching` 表示，待 QL `onPreviewSettled` 清除。
    func loadWordDocumentFormattedContentIfNeeded() {
        guard PreviewTypeClassifier.isWordDocumentFile(browseTarget.url.pathExtension) else {
            finishWordDocumentModeSwitch()
            return
        }
        guard office.wordDocumentMode == .formatted else { return }
        if content.officeRichText != nil {
            finishWordDocumentModeSwitch()
            return
        }

        let url = browseTarget.url
        // 已有 URL：仍保持 switching，等 QuickLook 视图上屏/settled。
        if content.officeURL == url {
            scheduleWordDocumentModeSwitchTimeout()
            return
        }

        wordFormattedLoadTask?.cancel()
        wordFormattedLoadTask = nil

        // 同步切换：不置整页 .loading；转圈只在工具栏切换钮上。
        suppressNestedObjectWillChange = true
        defer {
            suppressNestedObjectWillChange = false
            objectWillChange.send()
        }
        content.officeRichText = nil
        content.officeURL = url
        office.reloadToken &+= 1
        if case .loading = content.loadPhase {
            content.loadPhase = .loaded
        }
        scheduleWordDocumentModeSwitchTimeout()
    }

    /// 切回纯文本：丢掉重型 richText；保留 `officeURL` 作为格式化缓存。纯文本立即可用，立刻结束转圈。
    func releaseWordDocumentRichTextKeepingText() {
        wordFormattedLoadTask?.cancel()
        wordFormattedLoadTask = nil

        let hadRich = content.officeRichText != nil
        let wasLoading = content.isLoading
        let wasSwitching = office.isWordDocumentModeSwitching

        suppressNestedObjectWillChange = true
        defer {
            suppressNestedObjectWillChange = false
            objectWillChange.send()
        }

        if hadRich || wasLoading {
            content.officeRichText = nil
            if case .loading = content.loadPhase, !content.textContent.isEmpty {
                content.loadPhase = .loaded
            }
        }
        if wasSwitching {
            office.isWordDocumentModeSwitching = false
        }
    }

    func finishWordDocumentModeSwitch() {
        guard office.isWordDocumentModeSwitching else { return }
        office.isWordDocumentModeSwitching = false
    }

    /// QL 偶发不回调时的兜底，避免转圈永远不消失。
    private func scheduleWordDocumentModeSwitchTimeout() {
        let itemID = browseTarget.id
        wordFormattedLoadTask?.cancel()
        wordFormattedLoadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, !Task.isCancelled else { return }
            guard self.browseTarget.id == itemID else { return }
            self.finishWordDocumentModeSwitch()
            self.wordFormattedLoadTask = nil
        }
    }
}
