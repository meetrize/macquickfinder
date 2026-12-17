import Foundation

struct RemoteAIModel: Equatable, Identifiable, Sendable {
    var id: String { modelID }
    var modelID: String
    var displayName: String

    init(modelID: String, displayName: String? = nil) {
        self.modelID = modelID
        self.displayName = displayName ?? modelID
    }
}

enum AIModelCatalogError: Error, Equatable, LocalizedError {
    case invalidURL
    case missingAPIKey
    case noHTTPResponse
    case httpError(status: Int, bodySnippet: String)
    case decodeFailed
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L10n.Settings.AI.testInvalidURL
        case .missingAPIKey:
            return L10n.Settings.AI.testMissingKey
        case .noHTTPResponse:
            return L10n.Settings.AI.testNoHTTPResponse
        case .httpError(let status, let bodySnippet):
            let base = L10n.Settings.AI.testHTTPError(status)
            return bodySnippet.isEmpty ? base : base + " — " + bodySnippet
        case .decodeFailed:
            return L10n.Settings.AI.fetchModelsDecodeFailed
        case .network(let message):
            return message
        }
    }
}

enum AIModelCatalogFetcher {
    /// 拉取远端模型目录。成功时按 modelID 去重并稳定排序。
    static func fetch(
        provider: AIProviderConfig,
        apiKey: String?,
        session: URLSession = .shared
    ) async -> Result<[RemoteAIModel], AIModelCatalogError> {
        guard let baseURL = AIProviderAPIEndpoint.normalizedBaseURL(from: provider.baseURL) else {
            return .failure(.invalidURL)
        }
        if provider.kind.requiresAPIKey {
            guard let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.missingAPIKey)
            }
        }

        let url = AIProviderAPIEndpoint.modelsListURL(kind: provider.kind, baseURL: baseURL)
        let headers = AIProviderAPIEndpoint.modelsListHeaders(kind: provider.kind, apiKey: apiKey)

        do {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 20
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(.noHTTPResponse)
            }
            guard (200..<300).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let snippet = String(body.prefix(160))
                return .failure(.httpError(status: http.statusCode, bodySnippet: snippet))
            }

            do {
                let models = try parseModels(data: data, kind: provider.kind)
                return .success(models)
            } catch {
                return .failure(.decodeFailed)
            }
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }

    /// 供单测直接验证解析逻辑（不走网络）。
    static func parseModels(data: Data, kind: AIProviderKind) throws -> [RemoteAIModel] {
        switch kind {
        case .ollama:
            return try parseOllamaTags(data)
        default:
            return try parseOpenAICompatibleList(data)
        }
    }

    // MARK: - Parsers

    private static func parseOpenAICompatibleList(_ data: Data) throws -> [RemoteAIModel] {
        struct Payload: Decodable {
            struct Item: Decodable {
                var id: String
            }
            var data: [Item]?
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let ids = (payload.data ?? []).map(\.id).filter { !$0.isEmpty }
        return uniquedSorted(ids.map { RemoteAIModel(modelID: $0) })
    }

    private static func parseOllamaTags(_ data: Data) throws -> [RemoteAIModel] {
        struct Payload: Decodable {
            struct Item: Decodable {
                var name: String
            }
            var models: [Item]?
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let names = (payload.models ?? []).map(\.name).filter { !$0.isEmpty }
        return uniquedSorted(names.map { RemoteAIModel(modelID: $0) })
    }

    private static func uniquedSorted(_ models: [RemoteAIModel]) -> [RemoteAIModel] {
        var seen = Set<String>()
        var result: [RemoteAIModel] = []
        for model in models {
            if seen.insert(model.modelID).inserted {
                result.append(model)
            }
        }
        return result.sorted { $0.modelID.localizedCaseInsensitiveCompare($1.modelID) == .orderedAscending }
    }
}
