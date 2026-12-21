import Foundation

/// 联网快路径共用的 URLSession：开启代理时走设置里的 HTTP 代理（雅虎等境外源必需）。
enum WebResearchHTTPClient {
    static func session(for runtime: WebSearchRuntimeConfig) -> URLSession {
        guard let proxyURLString = runtime.resolvedProxyURLString(),
              let comps = URLComponents(string: proxyURLString),
              let host = comps.host,
              !host.isEmpty else {
            return .shared
        }
        let port = comps.port ?? 7890
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.connectionProxyDictionary = [
            "HTTPEnable": 1,
            "HTTPProxy": host,
            "HTTPPort": port,
            "HTTPSEnable": 1,
            "HTTPSProxy": host,
            "HTTPSPort": port,
        ]
        return URLSession(configuration: config)
    }

    static func get(
        url: URL,
        runtime: WebSearchRuntimeConfig,
        timeout: TimeInterval = 10,
        headers: [String: String] = [:]
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        let session = session(for: runtime)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}
