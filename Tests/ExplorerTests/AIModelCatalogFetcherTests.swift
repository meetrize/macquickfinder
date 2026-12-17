import Foundation
import Testing
@testable import Explorer

struct AIModelCatalogFetcherTests {
    @Test func parseOpenAICompatibleList() throws {
        let json = """
        {
          "object": "list",
          "data": [
            {"id": "gpt-4o", "object": "model"},
            {"id": "gpt-4.1", "object": "model"},
            {"id": "gpt-4o", "object": "model"}
          ]
        }
        """.data(using: .utf8)!

        let models = try AIModelCatalogFetcher.parseModels(data: json, kind: .openAI)
        #expect(models.map(\.modelID) == ["gpt-4.1", "gpt-4o"])
        #expect(models.map(\.displayName) == ["gpt-4.1", "gpt-4o"])
    }

    @Test func parseAnthropicModelsList() throws {
        let json = """
        {
          "data": [
            {"id": "claude-sonnet-4-5", "type": "model"},
            {"id": "claude-haiku-4-5", "type": "model"}
          ]
        }
        """.data(using: .utf8)!

        let models = try AIModelCatalogFetcher.parseModels(data: json, kind: .anthropic)
        #expect(models.map(\.modelID) == ["claude-haiku-4-5", "claude-sonnet-4-5"])
    }

    @Test func parseOllamaTags() throws {
        let json = """
        {
          "models": [
            {"name": "llama3.2:latest", "modified_at": "2024-01-01T00:00:00Z"},
            {"name": "llava", "size": 1}
          ]
        }
        """.data(using: .utf8)!

        let models = try AIModelCatalogFetcher.parseModels(data: json, kind: .ollama)
        #expect(models.map(\.modelID) == ["llama3.2:latest", "llava"])
    }

    @Test func parseEmptyOpenAIList() throws {
        let json = #"{"data":[]}"#.data(using: .utf8)!
        let models = try AIModelCatalogFetcher.parseModels(data: json, kind: .deepSeek)
        #expect(models.isEmpty)
    }

    @Test func modelsListURLAndHeaders() {
        let openAI = URL(string: "https://api.openai.com/v1")!
        #expect(
            AIProviderAPIEndpoint.modelsListURL(kind: .openAI, baseURL: openAI).absoluteString
                == "https://api.openai.com/v1/models"
        )
        #expect(
            AIProviderAPIEndpoint.modelsListHeaders(kind: .openAI, apiKey: "sk-test")["Authorization"]
                == "Bearer sk-test"
        )

        let anthropic = URL(string: "https://api.anthropic.com")!
        #expect(
            AIProviderAPIEndpoint.modelsListURL(kind: .anthropic, baseURL: anthropic).absoluteString
                == "https://api.anthropic.com/v1/models"
        )
        let anthropicHeaders = AIProviderAPIEndpoint.modelsListHeaders(kind: .anthropic, apiKey: "key")
        #expect(anthropicHeaders["x-api-key"] == "key")
        #expect(anthropicHeaders["anthropic-version"] == "2023-06-01")

        let ollama = URL(string: "http://localhost:11434")!
        #expect(
            AIProviderAPIEndpoint.modelsListURL(kind: .ollama, baseURL: ollama).absoluteString
                == "http://localhost:11434/api/tags"
        )
        #expect(AIProviderAPIEndpoint.modelsListHeaders(kind: .ollama, apiKey: nil).isEmpty)
    }
}
