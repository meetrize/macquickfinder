import Foundation

/// 注册默认检索适配器（App 启动时调用一次）。
enum WebResearchBootstrap {
    @MainActor
    private(set) static var deepAdapter: DeepResearchAdapter?

    @MainActor
    private(set) static var tinySearchAdapter: TinySearchAdapter?

    @MainActor
    private(set) static var openWebSearchAdapter: OpenWebSearchAdapter?

    @MainActor
    private(set) static var cascadeAdapter: CascadingLightSearchAdapter?

    @MainActor
    private static var lastLightFingerprint: String?

    @MainActor
    static func configureDefaults() {
        let web = WebResearchStore.shared
        let registry = AIToolRegistry.shared
        let tiny = TinySearchAdapter(web: web)
        tinySearchAdapter = tiny
        let openWeb = OpenWebSearchAdapter()
        openWebSearchAdapter = openWeb
        let cascade = CascadingLightSearchAdapter(web: web, tiny: tiny, openWeb: openWeb)
        cascadeAdapter = cascade
        // Light 工具只注册级联入口，避免 Tiny 与 Cascade 抢 first(where:)。
        registry.register(cascade)
        let deep = DeepResearchAdapter(web: web)
        deepAdapter = deep
        registry.register(deep)
        TinySearchRuntimeSupport.syncConfigFile(runtime: web.runtime)
        lastLightFingerprint = web.runtime.lightProcessFingerprint
        if web.gate != .off {
            tiny.prewarmMCPIfNeeded()
            if web.runtime.openWebSearchEnabled {
                openWeb.prewarmIfNeeded(runtime: web.runtime)
            }
        }
    }

    /// 仅在可执行文件/代理/超时等指纹变化时拆掉 MCP；避免设置页每个按键都杀进程。
    @MainActor
    static func invalidateLightRuntimeIfNeeded() {
        let runtime = WebResearchStore.shared.runtime
        TinySearchRuntimeSupport.syncConfigFile(runtime: runtime)
        let fingerprint = runtime.lightProcessFingerprint
        if lastLightFingerprint == fingerprint {
            return
        }
        lastLightFingerprint = fingerprint
        tinySearchAdapter?.invalidateMCPSession()
        openWebSearchAdapter?.invalidate()
        if WebResearchStore.shared.gate != .off {
            tinySearchAdapter?.prewarmMCPIfNeeded()
            if runtime.openWebSearchEnabled {
                openWebSearchAdapter?.prewarmIfNeeded(runtime: runtime)
            }
        }
    }
}
