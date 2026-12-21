import Foundation
import Network
import WebKit

/// AI 网页预览 WKWebView 的 HTTP CONNECT 代理（复用联网检索代理设置）。
enum AIURLPreviewProxy {
    /// 当前是否应对预览启用代理（需总开关 + 预览开关 + 合法 host/port）。
    @MainActor
    static var isActiveForPreview: Bool {
        let runtime = WebResearchStore.shared.runtime
        guard runtime.proxyEnabled, runtime.previewProxyEnabled else { return false }
        return runtime.resolvedPreviewProxyEndpoint() != nil
    }

    /// 配置 WKWebView：macOS 14+ 写入 `WKWebsiteDataStore.proxyConfigurations`。
    @MainActor
    static func apply(to configuration: WKWebViewConfiguration) {
        guard #available(macOS 14.0, *) else { return }
        guard let endpoint = WebResearchStore.shared.runtime.resolvedPreviewProxyEndpoint() else {
            return
        }
        let proxy = ProxyConfiguration(httpCONNECTProxy: endpoint)
        let store = WKWebsiteDataStore.nonPersistent()
        store.proxyConfigurations = [proxy]
        configuration.websiteDataStore = store
    }
}

extension WebSearchRuntimeConfig {
    /// 预览用代理端点；未启用或非法时 nil。
    func resolvedPreviewProxyEndpoint() -> NWEndpoint? {
        guard proxyEnabled, previewProxyEnabled else { return nil }
        let host = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, (1...65_535).contains(proxyPort) else { return nil }
        guard let port = NWEndpoint.Port(rawValue: UInt16(proxyPort)) else { return nil }
        return NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
    }
}
