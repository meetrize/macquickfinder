import Foundation

/// 跟踪进行中的 MCP 客户端，供「停止生成」时 terminate。
@MainActor
enum WebResearchRuntimeHub {
    private static var clients: [MinimalMCPStdioClient] = []

    static func register(_ client: MinimalMCPStdioClient) {
        clients.append(client)
    }

    static func cancelAll() async {
        let snapshot = clients
        clients.removeAll()
        for client in snapshot {
            await client.shutdown()
        }
    }
}
