import Foundation

/// 测试与离线演示用固定检索后端。
final class FakeWebSearchAdapter: AIToolAdapter, @unchecked Sendable {
    let id = "fake-web-search"

    var searchFixtures: [AIToolSource]
    var fetchBody: String

    init(
        searchFixtures: [AIToolSource] = [
            AIToolSource(
                title: "Example Release Notes",
                url: "https://example.com/releases",
                snippet: "Version 1.2.3 was released with search fixes."
            ),
            AIToolSource(
                title: "Example Docs",
                url: "https://example.com/docs",
                snippet: "Official documentation for the project."
            ),
        ],
        fetchBody: String = "Example page body explaining version 1.2.3 and migration notes."
    ) {
        self.searchFixtures = searchFixtures
        self.fetchBody = fetchBody
    }

    func supportedTools() -> Set<AIToolName> {
        [.webSearch, .webFetch]
    }

    func invoke(name: AIToolName, arguments: [String: Any]) async throws -> AIToolResult {
        switch name {
        case .webSearch:
            return AIToolResultTruncator.normalizeSearch(
                sources: searchFixtures,
                maxResults: 5
            )
        case .webFetch:
            guard let items = arguments["items"] as? [[String: Any]],
                  let first = items.first,
                  let urlString = first["url"] as? String else {
                return .failure(L10n.AI.WebResearch.invalidArgs)
            }
            switch AIToolURLPolicy.validatePublicHTTPURL(urlString) {
            case .failure(let rejection):
                return .failure(rejection.localizedDescription)
            case .success(let url):
                let source = AIToolSource(
                    title: url.host ?? url.absoluteString,
                    url: url.absoluteString,
                    snippet: String(fetchBody.prefix(200))
                )
                return AIToolResultTruncator.normalizeFetch(
                    sources: [source],
                    body: fetchBody,
                    maxChars: 12_000
                )
            }
        case .deepResearch:
            return .failure(L10n.AI.WebResearch.noAdapter)
        }
    }
}
