import Foundation

/// 供应商列表/连通性探测共用的 URL 与鉴权头拼装，避免 Tester 与 CatalogFetcher 漂移。
enum AIProviderAPIEndpoint {
    static func normalizedBaseURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        return url
    }

    static func modelsListURL(kind: AIProviderKind, baseURL: URL) -> URL {
        switch kind {
        case .ollama:
            return baseURL.appendingPathComponent("api/tags")
        case .anthropic:
            return baseURL.appendingPathComponent("v1/models")
        default:
            return baseURL.appendingPathComponent("models")
        }
    }

    static func modelsListHeaders(kind: AIProviderKind, apiKey: String?) -> [String: String] {
        switch kind {
        case .ollama:
            return [:]
        case .anthropic:
            var headers: [String: String] = ["anthropic-version": "2023-06-01"]
            if let apiKey, !apiKey.isEmpty {
                headers["x-api-key"] = apiKey
            }
            return headers
        default:
            var headers: [String: String] = [:]
            if let apiKey, !apiKey.isEmpty {
                headers["Authorization"] = "Bearer \(apiKey)"
            }
            return headers
        }
    }
}
