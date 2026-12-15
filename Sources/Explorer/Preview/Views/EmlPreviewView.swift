import SwiftUI
import WebKit

struct EmlPreviewView: View {
    let content: EmlPreviewContent
    let textContentInset: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            bodySection
            if !content.attachments.isEmpty {
                Divider()
                attachmentsSection
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow(label: L10n.Preview.Eml.from, value: content.headers.from)
            headerRow(label: L10n.Preview.Eml.to, value: content.headers.to)
            headerRow(label: L10n.Preview.Eml.cc, value: content.headers.cc)
            headerRow(label: L10n.Preview.Eml.subject, value: content.headers.subject)
            headerRow(label: L10n.Preview.Eml.date, value: content.headers.date)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var bodySection: some View {
        if let htmlBody = content.htmlBody, !htmlBody.isEmpty {
            EmlHTMLWebPreview(html: htmlBody, textContentInset: textContentInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let plainBody = content.plainBody, !plainBody.isEmpty {
            ScrollView {
                Text(plainBody)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(textContentInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(L10n.Preview.Eml.emptyBody)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var attachmentsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Preview.Eml.attachments)
                .font(.subheadline.weight(.semibold))
            ForEach(content.attachments) { attachment in
                HStack(spacing: 8) {
                    Image(systemName: "paperclip")
                        .foregroundStyle(.secondary)
                    Text(attachment.fileName)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(L10n.Preview.Eml.attachmentSize(attachment.size))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func headerRow(label: String, value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
                Text(value)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct EmlHTMLWebPreview: NSViewRepresentable {
    let html: String
    var textContentInset: CGFloat = 0

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: makeConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        load(into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.lastLoadedHTML != html
            || context.coordinator.lastInset != textContentInset else { return }
        load(into: webView, coordinator: context.coordinator)
    }

    private func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let pagePreferences = WKWebpagePreferences()
        pagePreferences.allowsContentJavaScript = false
        configuration.defaultWebpagePreferences = pagePreferences
        return configuration
    }

    private func load(into webView: WKWebView, coordinator: Coordinator) {
        webView.loadHTMLString(wrappedHTML(html, inset: textContentInset), baseURL: nil)
        coordinator.lastLoadedHTML = html
        coordinator.lastInset = textContentInset
    }

    private func wrappedHTML(_ html: String, inset: CGFloat) -> String {
        let insetPx = max(0, Int(inset.rounded()))
        let style = """
        html { padding: \(insetPx)px; box-sizing: border-box; }
        body { margin: 0; }
        """
        let lower = html.lowercased()
        if lower.contains("<html") {
            if lower.contains("<head") {
                return html.replacingOccurrences(
                    of: "<head>",
                    with: "<head><meta charset=\"utf-8\"><style>\(style)</style>",
                    options: .caseInsensitive,
                    range: html.range(of: "<head>", options: .caseInsensitive)
                )
            }
            return html.replacingOccurrences(
                of: "<html",
                with: "<html><head><meta charset=\"utf-8\"><style>\(style)</style></head>",
                options: .caseInsensitive,
                range: html.range(of: "<html", options: .caseInsensitive)
            )
        }
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><style>\(style)</style></head><body>\(html)</body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastLoadedHTML: String?
        var lastInset: CGFloat = -1

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            // 仅允许 loadHTMLString 的初始约空白页；拦截一切外链 / 重定向 / 表单。
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            if let url = navigationResponse.response.url, url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            // loadHTMLString 的主文档偶发无 URL；仅放行主帧，其余子资源一律拒绝。
            decisionHandler(navigationResponse.isForMainFrame ? .allow : .cancel)
        }
    }
}
