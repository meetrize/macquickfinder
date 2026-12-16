import Foundation

enum AIConnectionTestResult: Equatable {
    case success(String)
    case failure(String)
}

enum AIConnectionTester {
    /// 轻量连通性探测（不依赖完整 ChatService）。
    static func test(provider: AIProviderConfig, apiKey: String?) async -> AIConnectionTestResult {
        let base = provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let baseURL = URL(string: base), !base.isEmpty else {
            return .failure(L10n.Settings.AI.testInvalidURL)
        }

        do {
            switch provider.kind {
            case .ollama:
                return try await get(
                    url: baseURL.appendingPathComponent("api/tags"),
                    headers: [:]
                )
            case .anthropic:
                guard let apiKey, !apiKey.isEmpty else {
                    return .failure(L10n.Settings.AI.testMissingKey)
                }
                return try await get(
                    url: baseURL.appendingPathComponent("v1/models"),
                    headers: [
                        "x-api-key": apiKey,
                        "anthropic-version": "2023-06-01",
                    ]
                )
            default:
                if provider.kind.requiresAPIKey {
                    guard let apiKey, !apiKey.isEmpty else {
                        return .failure(L10n.Settings.AI.testMissingKey)
                    }
                }
                var headers: [String: String] = [:]
                if let apiKey, !apiKey.isEmpty {
                    headers["Authorization"] = "Bearer \(apiKey)"
                }
                return try await get(
                    url: baseURL.appendingPathComponent("models"),
                    headers: headers
                )
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private static func get(url: URL, headers: [String: String]) async throws -> AIConnectionTestResult {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            return .failure(L10n.Settings.AI.testNoHTTPResponse)
        }
        if (200..<300).contains(http.statusCode) {
            let bytes = data.count
            return .success(L10n.Settings.AI.testSuccess(http.statusCode, bytes))
        }
        let body = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let snippet = body.isEmpty ? "" : " — " + String(body.prefix(160))
        return .failure(L10n.Settings.AI.testHTTPError(http.statusCode) + snippet)
    }
}
