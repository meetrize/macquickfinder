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
