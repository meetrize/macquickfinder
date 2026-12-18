import AppKit
import SwiftUI
import WebKit

/// Markdown 预览：本地 WKWebView + marked GFM（真表格）+ 可选页内 Mermaid。
struct MarkdownWebPreview: NSViewRepresentable {
    let markdown: String
    let baseDirectoryURL: URL
    var textContentInset: CGFloat = 0
    @Binding var zoomScale: CGFloat
    @Binding var previewTextSelectionActive: Bool
    @Binding var searchQuery: String
    @Binding var searchNextToken: UInt
    @Binding var searchPrevToken: UInt
    @Binding var searchMatchCount: Int
    @Binding var searchCurrentIndex: Int
    @Binding var outlineEntries: [MarkdownOutlineEntry]
    var outlineJumpID: String = ""
    var outlineJumpToken: UInt = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(
            searchMatchCount: $searchMatchCount,
            searchCurrentIndex: $searchCurrentIndex,
            previewTextSelectionActive: $previewTextSelectionActive,
            outlineEntries: $outlineEntries
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.suppressesIncrementalRendering = true
        let controller = configuration.userContentController
        controller.add(context.coordinator, name: "selectionChanged")

        let webView = MarkdownPreviewWKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.onEffectiveAppearanceChanged = { [weak coordinator = context.coordinator] in
            coordinator?.reloadForAppearanceChange()
        }
        webView.onSendSelectionToAI = { [weak coordinator = context.coordinator] in
            coordinator?.sendSelectionToAI(nil)
        }
        context.coordinator.webView = webView
        context.coordinator.load(
            markdown: markdown,
            baseDirectoryURL: baseDirectoryURL,
            textContentInset: textContentInset,
            zoomScale: zoomScale,
            force: true
        )
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.webView = webView
        context.coordinator.previewTextSelectionActive = $previewTextSelectionActive
        context.coordinator.searchMatchCount = $searchMatchCount
        context.coordinator.searchCurrentIndex = $searchCurrentIndex
        context.coordinator.outlineEntries = $outlineEntries
        if let previewWebView = webView as? MarkdownPreviewWKWebView {
            previewWebView.onEffectiveAppearanceChanged = { [weak coordinator = context.coordinator] in
                coordinator?.reloadForAppearanceChange()
            }
            previewWebView.onSendSelectionToAI = { [weak coordinator = context.coordinator] in
                coordinator?.sendSelectionToAI(nil)
            }
        }

        context.coordinator.load(
            markdown: markdown,
            baseDirectoryURL: baseDirectoryURL,
            textContentInset: textContentInset,
            zoomScale: zoomScale,
            force: false
        )

        context.coordinator.syncSearch(
            query: searchQuery,
            nextToken: searchNextToken,
            prevToken: searchPrevToken
        )
        context.coordinator.syncOutlineJump(
            id: outlineJumpID,
            token: outlineJumpToken
        )
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var webView: WKWebView?
        var searchMatchCount: Binding<Int>
        var searchCurrentIndex: Binding<Int>
        var previewTextSelectionActive: Binding<Bool>
        var outlineEntries: Binding<[MarkdownOutlineEntry]>

        private var lastContentKey: String?
        private var lastAppliedZoom: CGFloat?
        private var lastMarkdown: String = ""
        private var lastBaseDirectoryURL: URL?
        private var lastTextContentInset: CGFloat = 0
        private var lastSearchQuery: String = ""
        private var lastSearchNextToken: UInt = 0
        private var lastSearchPrevToken: UInt = 0
        private var lastOutlineJumpToken: UInt = 0
        private var pageReady = false
        private var pendingSearchQuery: String?
        private var pendingSearchStep: Int = 0 // -1 prev, 1 next, 0 none
        private var pendingOutlineJumpID: String?

        init(
            searchMatchCount: Binding<Int>,
            searchCurrentIndex: Binding<Int>,
            previewTextSelectionActive: Binding<Bool>,
            outlineEntries: Binding<[MarkdownOutlineEntry]>
        ) {
            self.searchMatchCount = searchMatchCount
            self.searchCurrentIndex = searchCurrentIndex
            self.previewTextSelectionActive = previewTextSelectionActive
            self.outlineEntries = outlineEntries
        }

        func teardown() {
            pageReady = false
            outlineEntries.wrappedValue = []
            webView?.configuration.userContentController.removeScriptMessageHandler(forName: "selectionChanged")
            webView?.navigationDelegate = nil
            webView?.stopLoading()
            webView?.loadHTMLString("", baseURL: nil)
            webView = nil
        }

        func reloadForAppearanceChange() {
            guard let baseDirectoryURL = lastBaseDirectoryURL else { return }
            load(
                markdown: lastMarkdown,
                baseDirectoryURL: baseDirectoryURL,
                textContentInset: lastTextContentInset,
                zoomScale: lastAppliedZoom ?? 1,
                force: true
            )
        }

        func load(
            markdown: String,
            baseDirectoryURL: URL,
            textContentInset: CGFloat,
            zoomScale: CGFloat,
            force: Bool
        ) {
            guard let webView else { return }
            lastMarkdown = markdown
            lastBaseDirectoryURL = baseDirectoryURL
            lastTextContentInset = textContentInset

            let isDark = webView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let includeMermaid = MarkdownWebPreviewDocument.containsMermaidFence(markdown)
            let truncated = MarkdownWebPreviewDocument.isTruncatedContent(markdown)
            let options = MarkdownWebPreviewDocument.Options(
                themeIsDark: isDark,
                zoomScale: zoomScale,
                textContentInset: textContentInset,
                includeMermaid: includeMermaid,
                truncated: truncated,
                truncatedHint: L10n.Preview.Toolbar.searchTruncatedHint
            )
            let key = contentKey(
                markdown: markdown,
                baseDirectoryURL: baseDirectoryURL,
                options: options
            )
            if !force, lastContentKey == key {
                // 仅缩放变化时走 CSS，避免整页重建。
                applyZoomOnlyIfNeeded(zoomScale)
                return
            }

            guard let css = Self.loadResource("markdown-preview", ext: "css"),
                  let marked = Self.loadResource("marked", ext: "min.js"),
                  let runtime = Self.loadResource("markdown-preview-runtime", ext: "js") else {
                return
            }
            let mermaidJS = includeMermaid ? Self.loadResource("mermaid", ext: "min.js") : nil
            let html = MarkdownWebPreviewDocument.makeHTML(
                markdown: markdown,
                options: options,
                css: css,
                markedJS: marked,
                runtimeJS: runtime,
                mermaidJS: mermaidJS
            )
            pageReady = false
            lastContentKey = key
            lastAppliedZoom = zoomScale
            outlineEntries.wrappedValue = []
            webView.loadHTMLString(html, baseURL: baseDirectoryURL)
        }

        func syncOutlineJump(id: String, token: UInt) {
            guard lastOutlineJumpToken != token else { return }
            lastOutlineJumpToken = token
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if pageReady {
                runScrollToHeading(trimmed)
            } else {
                pendingOutlineJumpID = trimmed
            }
        }

        func syncSearch(query: String, nextToken: UInt, prevToken: UInt) {
            if lastSearchQuery != query {
                lastSearchQuery = query
                if pageReady {
                    runFind(query)
                } else {
                    pendingSearchQuery = query
                }
            }
            if lastSearchNextToken != nextToken {
                lastSearchNextToken = nextToken
                if pageReady {
                    runFindStep(next: true)
                } else {
                    pendingSearchStep = 1
                }
            }
            if lastSearchPrevToken != prevToken {
                lastSearchPrevToken = prevToken
                if pageReady {
                    runFindStep(next: false)
                } else {
                    pendingSearchStep = -1
                }
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "selectionChanged" else { return }
            let hasSelection: Bool = {
                if let body = message.body as? [String: Any], let flag = body["hasSelection"] as? Bool {
                    return flag
                }
                return false
            }()
            if previewTextSelectionActive.wrappedValue != hasSelection {
                previewTextSelectionActive.wrappedValue = hasSelection
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            pageReady = true
            refreshOutline()
            if let pendingSearchQuery {
                runFind(pendingSearchQuery)
                self.pendingSearchQuery = nil
            }
            switch pendingSearchStep {
            case 1: runFindStep(next: true)
            case -1: runFindStep(next: false)
            default: break
            }
            pendingSearchStep = 0
            if let pendingOutlineJumpID {
                runScrollToHeading(pendingOutlineJumpID)
                self.pendingOutlineJumpID = nil
            }
            refreshSelectionState()
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.isFileURL {
                decisionHandler(.allow)
                return
            }
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }

        private func applyZoomOnlyIfNeeded(_ zoomScale: CGFloat) {
            guard pageReady, let webView else { return }
            if lastAppliedZoom == zoomScale { return }
            lastAppliedZoom = zoomScale
            let script = "window.meofindMarkdown && window.meofindMarkdown.setZoom(\(zoomScale));"
            webView.evaluateJavaScript(script, completionHandler: nil)
        }

        @objc
        func sendSelectionToAI(_ sender: Any?) {
            guard let webView else { return }
            webView.evaluateJavaScript("window.meofindMarkdown.getSelection();") { result, _ in
                let text = (result as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                Task { @MainActor in
                    AIBridge.sendPreviewSelection(text, filePath: nil)
                }
            }
        }

        private func runFind(_ query: String) {
            guard let webView else { return }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            let js: String
            if trimmed.isEmpty {
                js = "window.meofindMarkdown.clearFind();"
            } else {
                let encoded = MarkdownWebPreviewDocument.jsonEncodeForScript(trimmed)
                js = "window.meofindMarkdown.find(\(encoded));"
            }
            webView.evaluateJavaScript(js) { [weak self] result, _ in
                self?.publishFindResult(result)
            }
        }

        private func runFindStep(next: Bool) {
            guard let webView else { return }
            let js = next
                ? "window.meofindMarkdown.findNext();"
                : "window.meofindMarkdown.findPrevious();"
            webView.evaluateJavaScript(js) { [weak self] result, _ in
                self?.publishFindResult(result)
            }
        }

        private func publishFindResult(_ result: Any?) {
            guard let dict = result as? [String: Any] else { return }
            let count = dict["count"] as? Int ?? 0
            let index = dict["index"] as? Int ?? -1
            if searchMatchCount.wrappedValue != count {
                searchMatchCount.wrappedValue = count
            }
            let displayIndex = index >= 0 ? index : 0
            if searchCurrentIndex.wrappedValue != displayIndex {
                searchCurrentIndex.wrappedValue = displayIndex
            }
        }

        private func refreshSelectionState() {
            guard let webView else { return }
            webView.evaluateJavaScript("window.meofindMarkdown.getSelection();") { [weak self] result, _ in
                let text = result as? String ?? ""
                let active = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                guard let self else { return }
                if self.previewTextSelectionActive.wrappedValue != active {
                    self.previewTextSelectionActive.wrappedValue = active
                }
            }
        }

        private func refreshOutline() {
            guard let webView else { return }
            webView.evaluateJavaScript("window.meofindMarkdown.getOutline();") { [weak self] result, _ in
                guard let self else { return }
                let entries = Self.parseOutline(result)
                if self.outlineEntries.wrappedValue != entries {
                    self.outlineEntries.wrappedValue = entries
                }
            }
        }

        private func runScrollToHeading(_ id: String) {
            guard let webView else { return }
            let encoded = MarkdownWebPreviewDocument.jsonEncodeForScript(id)
            let js = "window.meofindMarkdown.scrollToHeading(\(encoded));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        private static func parseOutline(_ result: Any?) -> [MarkdownOutlineEntry] {
            guard let rows = result as? [[String: Any]] else { return [] }
            var entries: [MarkdownOutlineEntry] = []
            entries.reserveCapacity(rows.count)
            for (index, row) in rows.enumerated() {
                let headingID = (row["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let level = row["level"] as? Int ?? 1
                guard !headingID.isEmpty else { continue }
                // ForEach 需要唯一 id；跳转仍用 DOM 标题 id（headingID）。
                entries.append(
                    MarkdownOutlineEntry(
                        id: "\(index):\(headingID)",
                        headingID: headingID,
                        level: max(1, min(level, 6)),
                        title: title
                    )
                )
            }
            return entries
        }

        private func contentKey(
            markdown: String,
            baseDirectoryURL: URL,
            options: MarkdownWebPreviewDocument.Options
        ) -> String {
            let theme = options.themeIsDark ? "d" : "l"
            let mermaid = options.includeMermaid ? "1" : "0"
            let trunc = options.truncated ? "1" : "0"
            // zoom 变化不强制整页 reload（见 applyZoomOnlyIfNeeded）
            return "\(baseDirectoryURL.path)|\(theme)|\(mermaid)|\(trunc)|\(Int(options.textContentInset))|\(markdown.count)|\(markdown.hashValue)"
        }

        private static func loadResource(_ name: String, ext: String) -> String? {
            guard let url = Bundle.module.url(forResource: name, withExtension: ext),
                  let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8),
                  !text.isEmpty else {
                return nil
            }
            return text
        }
    }
}

private final class MarkdownPreviewWKWebView: WKWebView {
    var onEffectiveAppearanceChanged: (() -> Void)?
    var onSendSelectionToAI: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onEffectiveAppearanceChanged?()
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        evaluateJavaScript("window.meofindMarkdown.getSelection();") { [weak self, weak menu] result, _ in
            let text = (result as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let self, let menu else { return }
            DispatchQueue.main.async {
                menu.addItem(NSMenuItem.separator())
                let item = NSMenuItem(
                    title: L10n.AI.Preview.sendToAI,
                    action: #selector(MarkdownPreviewWKWebView.sendSelectionToAIAction(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                menu.addItem(item)
            }
        }
    }

    @objc
    private func sendSelectionToAIAction(_ sender: Any?) {
        onSendSelectionToAI?()
    }
}

extension MarkdownWebPreviewDocument {
    static func jsonEncodeForScript(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }
}
