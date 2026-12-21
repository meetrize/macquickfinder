import AppKit
import Foundation

/// AI `open` 动作：在预览面板内加载 HTTP(S) URL，并把成功/失败回传给应用流程。
@MainActor
final class AIURLPreviewController: ObservableObject {
    static let shared = AIURLPreviewController()

    /// 页面可见正文截断上限（写入本机摘要）。
    static let pageTextMaxChars = 3_000
    /// `didFinish` 后等待前端异步渲染再抓文本。
    static let pageSettleDelay: TimeInterval = 0.4

    enum LoadResult: Equatable {
        case succeeded(title: String, finalURL: URL, pageText: String)
        case failed(String)
        case timedOut
    }

    @Published private(set) var activeURL: URL?
    @Published private(set) var displayedURL: URL?
    @Published private(set) var pageTitle: String = ""
    @Published private(set) var lastPageText: String = ""
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    /// 地址栏文案（可编辑）；导航完成时在未编辑状态下回写。
    @Published var addressBarText: String = ""

    /// 每次 `presentAndLoad` / 导航请求递增，供 WKWebView 忽略过期回调。
    private(set) var loadGeneration: Int = 0

    private var pendingContinuation: CheckedContinuation<LoadResult, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var isEditingAddressBar = false

    var isActive: Bool { activeURL != nil }

    /// 确保预览面板可见后加载 URL，等待导航结束或超时。
    func presentAndLoad(
        _ url: URL,
        timeout: TimeInterval = 30
    ) async -> LoadResult {
        finishPending(.failed(L10n.AI.Actions.openSuperseded))
        ensurePreviewPanelVisible()
        beginNavigation(to: url, waitForResult: true)

        let generation = loadGeneration
        return await withCheckedContinuation { continuation in
            pendingContinuation = continuation
            timeoutTask?.cancel()
            timeoutTask = Task { @MainActor in
                let nanos = UInt64(max(timeout, 0.5) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled else { return }
                guard self.loadGeneration == generation else { return }
                self.isLoading = false
                self.lastError = Self.timeoutErrorMessage()
                self.finishPending(.timedOut)
            }
        }
    }

    /// 超时文案：未开预览代理时提示可能需代理（如 futunn）。
    private static func timeoutErrorMessage() -> String {
        let runtime = WebResearchStore.shared.runtime
        if runtime.shouldProxyAIPreview {
            return L10n.AI.Actions.openTimedOut
        }
        if #available(macOS 14.0, *) {
            return "\(L10n.AI.Actions.openTimedOut) \(L10n.AI.Actions.openTimedOutProxyHint)"
        }
        return "\(L10n.AI.Actions.openTimedOut) \(L10n.AI.Actions.openTimedOutProxyHintLegacy)"
    }

    /// 地址栏回车 / 前往：解析并加载；不阻塞等待（用户手动导航）。
    @discardableResult
    func submitAddressBar() -> Bool {
        let raw = addressBarText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return false }
        guard let url = Self.parseUserEnteredURL(raw) else {
            lastError = L10n.AI.Actions.openInvalidURL
            return false
        }
        isEditingAddressBar = false
        finishPending(.failed(L10n.AI.Actions.openSuperseded))
        beginNavigation(to: url, waitForResult: false)
        return true
    }

    /// 重新加载当前地址栏或已显示 URL。
    func reload() {
        if submitAddressBar() { return }
        if let url = displayedURL ?? activeURL {
            finishPending(.failed(L10n.AI.Actions.openSuperseded))
            beginNavigation(to: url, waitForResult: false)
        }
    }

    func setAddressBarEditing(_ editing: Bool) {
        isEditingAddressBar = editing
        if !editing, let displayedURL, addressBarText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addressBarText = displayedURL.absoluteString
        }
    }

    /// 关闭网页遮罩并恢复文件预览。用户点选文件、换目录，或点面板 X 时调用。
    func dismiss() {
        timeoutTask?.cancel()
        timeoutTask = nil
        finishPending(.failed(L10n.AI.Actions.openDismissed))
        activeURL = nil
        displayedURL = nil
        pageTitle = ""
        lastPageText = ""
        addressBarText = ""
        isLoading = false
        lastError = nil
        isEditingAddressBar = false
        loadGeneration += 1
    }

    func reportNavigationFinished(
        title: String?,
        url: URL?,
        pageText: String?,
        generation: Int
    ) {
        guard generation == loadGeneration else { return }
        let finalURL = url ?? activeURL ?? displayedURL
        displayedURL = finalURL
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pageTitle = title
        } else if let finalURL {
            pageTitle = finalURL.host ?? finalURL.absoluteString
        }
        if !isEditingAddressBar, let finalURL {
            addressBarText = finalURL.absoluteString
        }
        let clipped = Self.clipPageText(pageText ?? "")
        lastPageText = clipped
        isLoading = false
        lastError = nil
        if let finalURL {
            finishPending(.succeeded(title: pageTitle, finalURL: finalURL, pageText: clipped))
        } else {
            finishPending(.failed(L10n.AI.Actions.openFailed))
        }
    }

    func reportNavigationFailed(_ message: String, generation: Int) {
        guard generation == loadGeneration else { return }
        isLoading = false
        lastError = message
        finishPending(.failed(message))
    }

    nonisolated static func clipPageText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count <= pageTextMaxChars { return trimmed }
        let prefix = String(trimmed.prefix(pageTextMaxChars))
        return prefix + "\n… (\(trimmed.count - pageTextMaxChars) more chars)"
    }

    private func beginNavigation(to url: URL, waitForResult: Bool) {
        _ = waitForResult
        loadGeneration += 1
        activeURL = url
        displayedURL = url
        if !isEditingAddressBar {
            addressBarText = url.absoluteString
        }
        pageTitle = ""
        lastPageText = ""
        lastError = nil
        isLoading = true
    }

    private func finishPending(_ result: LoadResult) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        continuation.resume(returning: result)
    }

    private func ensurePreviewPanelVisible() {
        let layout = ActiveWindowLayoutCenter.shared.keyWindowLayout
            ?? ActiveWindowLayoutCenter.shared.resolveLayoutForOutputPanel()
        guard let layout else { return }
        layout.showPreview = true
        layout.isPreviewContentCollapsed = false
        _ = layout.focusOrCreatePanel(.preview, defaultRegion: .trailing)
    }

    /// 解析用户输入：补全 `http://`；支持 `localhost:8080` 等裸主机。
    nonisolated static func parseUserEnteredURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let parsed = URL(string: trimmed),
           let scheme = parsed.scheme?.lowercased(),
           ["http", "https", "file"].contains(scheme) {
            return parsed
        }

        if trimmed.hasPrefix("//"), let parsed = URL(string: "http:\(trimmed)") {
            return parsed
        }

        if trimmed.contains("://") {
            return URL(string: trimmed)
        }

        let withHTTP = "http://\(trimmed)"
        if let parsed = URL(string: withHTTP), parsed.host != nil {
            return parsed
        }
        return URL(string: withHTTP)
    }
}
