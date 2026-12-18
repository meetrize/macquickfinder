import AppKit
import Foundation
import WebKit

/// 对本地 HTML 做离屏加载并抓取可见正文 / 可选截图，供 AI `open` 验收采证。
@MainActor
enum AILocalHTMLPageProbe {
    /// 异步请求（K 线拉行情等）落地后再抓文本。
    nonisolated static let defaultSettle: TimeInterval = 1.5
    nonisolated static let defaultTimeout: TimeInterval = 12

    struct CaptureResult: Sendable {
        var pageText: String
        /// JPEG（优先）或 PNG，已压到附件上限内。
        var imageData: Data?
        var imageMIMEType: String?
    }

    static func captureVisibleText(
        fileURL: URL,
        settle: TimeInterval = 1.5,
        timeout: TimeInterval = 12
    ) async -> String {
        await capture(fileURL: fileURL, settle: settle, timeout: timeout, includeSnapshot: false).pageText
    }

    /// 离屏加载后同时采页文与预览截图（Vision 验收用）。
    static func capture(
        fileURL: URL,
        settle: TimeInterval = 1.5,
        timeout: TimeInterval = 12,
        includeSnapshot: Bool
    ) async -> CaptureResult {
        let ext = fileURL.pathExtension.lowercased()
        guard ["html", "htm", "xhtml"].contains(ext) else {
            return CaptureResult(pageText: "", imageData: nil, imageMIMEType: nil)
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return CaptureResult(pageText: "", imageData: nil, imageMIMEType: nil)
        }

        let harness = ProbeHarness(settle: settle, includeSnapshot: includeSnapshot)
        return await harness.capture(fileURL: fileURL, timeout: timeout)
    }

    private final class ProbeHarness: NSObject, WKNavigationDelegate {
        private let settle: TimeInterval
        private let includeSnapshot: Bool
        private var webView: WKWebView?
        private var continuation: CheckedContinuation<CaptureResult, Never>?
        private var finished = false
        private var settleTask: Task<Void, Never>?
        private var timeoutTask: Task<Void, Never>?

        init(settle: TimeInterval, includeSnapshot: Bool) {
            self.settle = settle
            self.includeSnapshot = includeSnapshot
        }

        func capture(fileURL: URL, timeout: TimeInterval) async -> CaptureResult {
            await withCheckedContinuation { continuation in
                self.continuation = continuation

                let config = WKWebViewConfiguration()
                config.websiteDataStore = .nonPersistent()
                let view = WKWebView(
                    frame: CGRect(x: 0, y: 0, width: 800, height: 600),
                    configuration: config
                )
                view.navigationDelegate = self
                self.webView = view

                let access = fileURL.deletingLastPathComponent()
                view.loadFileURL(fileURL, allowingReadAccessTo: access)

                let timeoutNanos = UInt64(max(timeout, 1) * 1_000_000_000)
                timeoutTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: timeoutNanos)
                    self.finish(with: CaptureResult(pageText: "", imageData: nil, imageMIMEType: nil))
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            settleTask?.cancel()
            settleTask = Task { @MainActor in
                let nanos = UInt64(max(self.settle, 0.3) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled else { return }
                let text: String = await withCheckedContinuation { cont in
                    webView.evaluateJavaScript(
                        "(document.body && (document.body.innerText || document.body.textContent)) || ''"
                    ) { result, _ in
                        let raw = (result as? String) ?? ""
                        cont.resume(returning: AIURLPreviewController.clipPageText(raw))
                    }
                }
                guard !Task.isCancelled else { return }

                var imageData: Data?
                var mime: String?
                if self.includeSnapshot {
                    if let encoded = await Self.snapshotEncoded(from: webView) {
                        imageData = encoded.data
                        mime = encoded.mimeType
                    }
                }
                self.finish(
                    with: CaptureResult(
                        pageText: text,
                        imageData: imageData,
                        imageMIMEType: mime
                    )
                )
            }
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            finish(
                with: CaptureResult(
                    pageText: "page_load_failed: \(error.localizedDescription)",
                    imageData: nil,
                    imageMIMEType: nil
                )
            )
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            finish(
                with: CaptureResult(
                    pageText: "page_load_failed: \(error.localizedDescription)",
                    imageData: nil,
                    imageMIMEType: nil
                )
            )
        }

        private func finish(with result: CaptureResult) {
            guard !finished else { return }
            finished = true
            settleTask?.cancel()
            timeoutTask?.cancel()
            settleTask = nil
            timeoutTask = nil
            webView?.navigationDelegate = nil
            webView?.stopLoading()
            webView = nil
            continuation?.resume(returning: result)
            continuation = nil
        }

        private static func snapshotEncoded(from webView: WKWebView) async -> (data: Data, mimeType: String)? {
            let image: NSImage? = await withCheckedContinuation { cont in
                webView.takeSnapshot(with: nil) { image, _ in
                    cont.resume(returning: image)
                }
            }
            guard let image else { return nil }
            return AITaskAcceptanceVision.encodeSnapshot(image)
        }
    }
}
