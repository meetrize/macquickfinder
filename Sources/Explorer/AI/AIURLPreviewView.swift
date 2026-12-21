import AppKit
import Network
import SwiftUI
import WebKit

/// 预览面板内的 AI URL 浏览器（覆盖在文件预览之上）。
struct AIURLPreviewPanel: View {
    @ObservedObject private var controller = AIURLPreviewController.shared
    @ObservedObject private var webResearch = WebResearchStore.shared
    @State private var addressFieldFocused = false

    private var previewProxyLabel: String? {
        guard webResearch.runtime.shouldProxyAIPreview,
              let host = webResearch.runtime.resolvedPreviewProxyHost,
              let port = webResearch.runtime.resolvedPreviewProxyPort else {
            return nil
        }
        return "\(host):\(port)"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    statusIcon

                    AIURLAddressField(
                        text: $controller.addressBarText,
                        placeholder: L10n.AI.Actions.openAddressPlaceholder,
                        isFocused: $addressFieldFocused,
                        onSubmit: { controller.submitAddressBar() },
                        onEditingChanged: { controller.setAddressBarEditing($0) }
                    )
                    .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 24)

                    if let proxy = previewProxyLabel {
                        Text(L10n.AI.Actions.openPreviewProxyBadge(proxy))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                            .help(L10n.Settings.AI.WebResearch.previewProxyEnabled)
                    }

                    Button {
                        controller.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .disabled(controller.addressBarText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && controller.activeURL == nil)
                    .help(L10n.AI.Actions.openReload)

                    Button {
                        controller.dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.AI.Actions.openPreviewClose)
                }

                if !controller.pageTitle.isEmpty || controller.lastError != nil {
                    HStack(spacing: 6) {
                        if !controller.pageTitle.isEmpty {
                            Text(controller.pageTitle)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                        if let error = controller.lastError {
                            Text(error)
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                                .lineLimit(2)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(TextEditingKeyMonitor(isActive: addressFieldFocused))

            Divider()

            if let url = controller.activeURL {
                AIURLWebView(
                    url: url,
                    generation: controller.loadGeneration,
                    proxyHost: webResearch.runtime.resolvedPreviewProxyHost,
                    proxyPort: webResearch.runtime.resolvedPreviewProxyPort
                )
                .id(proxyWebViewIdentity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// 代理变更时重建 WKWebView（proxyConfigurations 需在创建前设置）。
    private var proxyWebViewIdentity: String {
        "\(webResearch.runtime.resolvedPreviewProxyHost ?? "direct"):\(webResearch.runtime.resolvedPreviewProxyPort ?? 0)"
    }

    @ViewBuilder
    private var statusIcon: some View {
        if controller.isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(width: 14, height: 14)
        } else if controller.lastError != nil {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 11))
                .frame(width: 14, height: 14)
        } else {
            Image(systemName: "globe")
                .foregroundStyle(.secondary)
                .font(.system(size: 11))
                .frame(width: 14, height: 14)
        }
    }
}

/// 使用 `KeyEquivalentTextField`，保证 ⌘V/C/X/A/Z。
private struct AIURLAddressField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    @Binding var isFocused: Bool
    var onSubmit: () -> Void
    var onEditingChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            isFocused: $isFocused,
            onSubmit: onSubmit,
            onEditingChanged: onEditingChanged
        )
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = KeyEquivalentTextFields.plain(frame: .zero)
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.focusRingType = .default
        field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        field.placeholderString = placeholder
        field.stringValue = text
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submitFromField(_:))
        field.cell?.lineBreakMode = .byTruncatingMiddle
        field.cell?.sendsActionOnEndEditing = false
        context.coordinator.field = field
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.isFocused = $isFocused
        context.coordinator.onSubmit = onSubmit
        context.coordinator.onEditingChanged = onEditingChanged
        field.placeholderString = placeholder
        context.coordinator.applyText(text, force: false)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>
        var onSubmit: () -> Void
        var onEditingChanged: (Bool) -> Void
        weak var field: NSTextField?
        private var isApplying = false

        init(
            text: Binding<String>,
            isFocused: Binding<Bool>,
            onSubmit: @escaping () -> Void,
            onEditingChanged: @escaping (Bool) -> Void
        ) {
            self.text = text
            self.isFocused = isFocused
            self.onSubmit = onSubmit
            self.onEditingChanged = onEditingChanged
        }

        func applyText(_ value: String, force: Bool) {
            guard let field else { return }
            if !force, field.stringValue == value { return }
            if field.currentEditor() != nil, !force { return }
            isApplying = true
            field.stringValue = value
            isApplying = false
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            isFocused.wrappedValue = true
            onEditingChanged(true)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            isFocused.wrappedValue = false
            onEditingChanged(false)
        }

        func controlTextDidChange(_ obj: Notification) {
            guard !isApplying, let field else { return }
            text.wrappedValue = field.stringValue
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit()
                return true
            }
            return false
        }

        @objc func submitFromField(_ sender: Any?) {
            onSubmit()
        }
    }
}

private struct AIURLWebView: NSViewRepresentable {
    let url: URL
    let generation: Int
    var proxyHost: String?
    var proxyPort: Int?

    func makeCoordinator() -> Coordinator {
        Coordinator(generation: generation)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        Self.applyPreviewProxyIfNeeded(
            to: configuration,
            host: proxyHost,
            port: proxyPort
        )
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        context.coordinator.load(url, into: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.generation = generation
        if context.coordinator.lastLoadedURL != url {
            context.coordinator.load(url, into: webView)
        }
    }

    /// macOS 14+：`WKWebsiteDataStore.proxyConfigurations` 走 HTTP CONNECT（Clash 7890 混合端口可用）。
    private static func applyPreviewProxyIfNeeded(
        to configuration: WKWebViewConfiguration,
        host: String?,
        port: Int?
    ) {
        guard let host, let port, (1...65_535).contains(port) else { return }
        if #available(macOS 14.0, *) {
            guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else { return }
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort)
            let proxy = ProxyConfiguration(httpCONNECTProxy: endpoint)
            let store = WKWebsiteDataStore.nonPersistent()
            store.proxyConfigurations = [proxy]
            configuration.websiteDataStore = store
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var generation: Int
        var lastLoadedURL: URL?

        init(generation: Int) {
            self.generation = generation
        }

        func load(_ url: URL, into webView: WKWebView) {
            lastLoadedURL = url
            webView.load(URLRequest(url: url))
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let title = webView.title
            let url = webView.url
            let capturedGeneration = generation
            Task { @MainActor in
                // 短暂 settle，便于前端异步渲染后再抓可见正文。
                let nanos = UInt64(AIURLPreviewController.pageSettleDelay * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard capturedGeneration == AIURLPreviewController.shared.loadGeneration else { return }
                let pageText = await Self.captureVisiblePageText(from: webView)
                AIURLPreviewController.shared.reportNavigationFinished(
                    title: title,
                    url: url,
                    pageText: pageText,
                    generation: capturedGeneration
                )
            }
        }

        /// 抓取页面可见文本；失败返回 nil（摘要记 unavailable，不拖垮 open）。
        private static func captureVisiblePageText(from webView: WKWebView) async -> String? {
            let script = """
            (function() {
              try {
                var body = document.body ? (document.body.innerText || '') : '';
                if (body && body.trim().length > 0) return body;
                return document.documentElement
                  ? (document.documentElement.innerText || '')
                  : '';
              } catch (e) {
                return '';
              }
            })()
            """
            do {
                let result = try await webView.evaluateJavaScript(script)
                if let text = result as? String {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : trimmed
                }
                return nil
            } catch {
                return nil
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportFailure(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            reportFailure(error)
        }

        private func reportFailure(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                return
            }
            let message = error.localizedDescription
            Task { @MainActor in
                AIURLPreviewController.shared.reportNavigationFailed(
                    message,
                    generation: generation
                )
            }
        }
    }
}
