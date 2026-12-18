import Foundation
import Testing
@testable import Explorer

@MainActor
struct AIProviderStoreTests {
    private func makeStore() -> (AIProviderStore, URL) {
        let suite = "AIProviderStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIProviderStoreTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("ai-providers.json")
        let store = AIProviderStore(defaultsStore: defaults, storageURL: url)
        return (store, url)
    }

    @Test func addProviderPersistsWithoutAPIKeyPlaintext() throws {
        let (store, url) = makeStore()
        store.addProvider(kind: .deepSeek)
        #expect(store.providers.count == 1)
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8) ?? ""
        #expect(!text.lowercased().contains("sk-"))
        #expect(text.contains("deepSeek") || text.contains("DeepSeek") || text.contains("deepseek"))
    }

    @Test func apiKeyRoundTripViaFileStore() throws {
        let (store, url) = makeStore()
        store.addProvider(kind: .openAI)
        let id = store.providers[0].id
        let account = "test-ai-key-\(UUID().uuidString)"
        var provider = store.providers[0]
        provider.apiKeyRef = account
        store.updateProvider(provider)
        try store.setAPIKey("sk-test-secret", for: id)
        #expect(store.hasAPIKey(for: id))
        #expect(store.apiKey(for: id) == "sk-test-secret")

        let keysURL = url.deletingLastPathComponent().appendingPathComponent("ai-api-keys.json")
        let data = try Data(contentsOf: keysURL)
        let text = String(data: data, encoding: .utf8) ?? ""
        #expect(text.contains("sk-test-secret"))
        // providers JSON 仍不含明文 key
        let providersText = String(data: try Data(contentsOf: url), encoding: .utf8) ?? ""
        #expect(!providersText.contains("sk-test-secret"))
    }

    @Test func defaultsFallbackAndPrune() {
        let (store, _) = makeStore()
        store.addProvider(kind: .ollama)
        let provider = store.providers[0]
        let model = provider.models[0]
        let ref = AIModelRef(providerID: provider.id, modelConfigID: model.id)
        store.setDefault(.global, to: ref)
        store.setDefault(.vision, to: ref)
        #expect(store.resolvedModel(for: .vision)?.1.id == model.id)

        store.removeProvider(id: provider.id)
        #expect(store.defaults.global == nil)
        #expect(store.defaults.vision == nil)
    }

    @Test func customModelCanBeAdded() {
        let (store, _) = makeStore()
        store.addProvider(kind: .openAICompatible)
        var provider = store.providers[0]
        provider.models.append(AIModelConfig(modelID: "local-7b", displayName: "Local 7B"))
        store.updateProvider(provider)
        #expect(store.providers[0].models.contains { $0.modelID == "local-7b" })
    }

    @Test func addModelsDeduplicatesByModelID() {
        let (store, _) = makeStore()
        store.addProvider(kind: .openAICompatible)
        let id = store.providers[0].id
        let before = store.providers[0].models.count
        store.addModels(
            [
                AIModelConfig(modelID: "default", displayName: "Default again"),
                AIModelConfig(modelID: "extra-1", displayName: "Extra 1"),
                AIModelConfig(modelID: "extra-1", displayName: "Extra 1 dup"),
            ],
            to: id
        )
        #expect(store.providers[0].models.count == before + 1)
        #expect(store.providers[0].models.filter { $0.modelID == "extra-1" }.count == 1)
        #expect(store.providers[0].models.contains { $0.modelID == "default" && $0.displayName != "Default again" })
    }

    @Test func addProviderWithDetailsAndDefault() throws {
        let (store, _) = makeStore()
        let id = store.addProvider(
            kind: .openAICompatible,
            displayName: "Local Gateway",
            baseURL: "http://127.0.0.1:9000/v1",
            apiKey: "sk-local",
            setAsDefault: true
        )
        #expect(store.providers[0].displayName == "Local Gateway")
        #expect(store.providers[0].baseURL == "http://127.0.0.1:9000/v1")
        #expect(store.apiKey(for: id) == "sk-local")
        #expect(store.isDefaultProvider(id))
    }

    @Test func defaultProviderAndModelAreExclusive() {
        let (store, _) = makeStore()
        let a = store.addProvider(kind: .ollama, setAsDefault: true)
        let b = store.addProvider(kind: .openAICompatible, setAsDefault: false)
        #expect(store.isDefaultProvider(a))
        store.setDefaultProvider(id: b)
        #expect(store.isDefaultProvider(b))
        #expect(!store.isDefaultProvider(a))

        store.addModels([AIModelConfig(modelID: "extra", displayName: "Extra")], to: b)
        let providerB = store.providers.first { $0.id == b }!
        let model0 = providerB.models[0]
        let model1 = providerB.models.first { $0.modelID == "extra" }!
        store.setDefaultModel(providerID: b, modelConfigID: model1.id)
        #expect(store.isDefaultModel(providerID: b, modelConfigID: model1.id))
        #expect(!store.isDefaultModel(providerID: b, modelConfigID: model0.id))
        store.setDefaultModel(providerID: b, modelConfigID: model0.id)
        #expect(store.isDefaultModel(providerID: b, modelConfigID: model0.id))
        #expect(!store.isDefaultModel(providerID: b, modelConfigID: model1.id))
    }

    @Test func moveProvidersReordersPersistedList() throws {
        let (store, url) = makeStore()
        let first = store.addProvider(kind: .ollama, displayName: "A")
        let second = store.addProvider(kind: .openAICompatible, displayName: "B")
        #expect(store.providers.map(\.id) == [first, second])
        store.moveProviders(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(store.providers.map(\.id) == [second, first])

        struct FilePayload: Codable { var providers: [AIProviderConfig] }
        let decoded = try JSONDecoder().decode(FilePayload.self, from: Data(contentsOf: url))
        #expect(decoded.providers.map(\.id) == [second, first])
    }

    @Test func removeModelPrunesDefaults() {
        let (store, _) = makeStore()
        store.addProvider(kind: .ollama)
        let provider = store.providers[0]
        let model = provider.models[0]
        store.setDefault(.global, to: AIModelRef(providerID: provider.id, modelConfigID: model.id))
        store.removeModel(modelConfigID: model.id, from: provider.id)
        #expect(!store.providers[0].models.contains { $0.id == model.id })
        #expect(store.defaults.global?.modelConfigID != model.id)
    }
}
