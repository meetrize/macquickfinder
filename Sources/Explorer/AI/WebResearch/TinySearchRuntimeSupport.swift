import Foundation

/// 同步 TinySearch 本机配置，并为 MCP 子进程准备代理相关环境变量。
enum TinySearchRuntimeSupport {
    /// 国内常见行情 / 搜索站点：走代理时默认绕过，避免东财等被拖慢。
    static let defaultProxyBypassHosts = [
        "eastmoney.com",
        "sina.com.cn",
        "qq.com",
        "gtimg.cn",
        "baidu.com",
        "bing.com",
        "so.com",
        "163.com",
        "xueqiu.com",
        "10jqka.com.cn",
        "127.0.0.1",
        "localhost",
    ].joined(separator: ",")

    static var configDirectoryURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tinysearch", isDirectory: true)
    }

    static var configFileURL: URL {
        configDirectoryURL.appendingPathComponent("tinysearch_config.json", isDirectory: false)
    }

    /// 写出 TinySearch JSON（超时、HTTP-first、可选 browser 代理）。
    @discardableResult
    static func syncConfigFile(runtime: WebSearchRuntimeConfig) -> URL {
        let dir = configDirectoryURL
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        var dict: [String: Any] = [
            "search_backend": "ddgs",
            "ddgs_timeout_seconds": 5.0,
            "ddgs_backend": "duckduckgo",
            "search_region": "cn-zh",
            "scrape_http_first": true,
        ]

        if let proxy = runtime.resolvedProxyURLString() {
            dict["browser_proxy_server"] = proxy
            dict["browser_proxy_bypass"] = runtime.resolvedProxyBypass()
        } else {
            dict["browser_proxy_server"] = ""
            dict["browser_proxy_bypass"] = ""
        }

        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: configFileURL, options: .atomic)
        }
        return configFileURL
    }

    /// 合并进 MCP / Doctor 子进程的环境变量。
    static func processEnvironment(runtime: WebSearchRuntimeConfig) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extras = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        let pathEnv = env["PATH"] ?? ""
        env["PATH"] = pathEnv.isEmpty ? extras : "\(extras):\(pathEnv)"

        let configPath = syncConfigFile(runtime: runtime).path
        env["TINYSEARCH_CONFIG_PATH"] = configPath

        let proxyKeys = [
            "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY",
            "http_proxy", "https_proxy", "all_proxy",
            "NO_PROXY", "no_proxy",
            "TINYSEARCH_BROWSER_PROXY_SERVER",
            "TINYSEARCH_BROWSER_PROXY_USERNAME",
            "TINYSEARCH_BROWSER_PROXY_PASSWORD",
            "TINYSEARCH_BROWSER_PROXY_BYPASS",
        ]

        if let proxy = runtime.resolvedProxyURLString() {
            let bypass = runtime.resolvedProxyBypass()
            env["HTTP_PROXY"] = proxy
            env["HTTPS_PROXY"] = proxy
            env["ALL_PROXY"] = proxy
            env["http_proxy"] = proxy
            env["https_proxy"] = proxy
            env["all_proxy"] = proxy
            env["NO_PROXY"] = bypass
            env["no_proxy"] = bypass
            env["TINYSEARCH_BROWSER_PROXY_SERVER"] = proxy
            env["TINYSEARCH_BROWSER_PROXY_BYPASS"] = bypass
        } else {
            for key in proxyKeys {
                env.removeValue(forKey: key)
            }
        }
        return env
    }
}
