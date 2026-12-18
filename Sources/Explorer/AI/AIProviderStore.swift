import Combine
import Foundation

/// 供应商配置权威源：providers JSON + API Key 同目录文件（非钥匙串）。
@MainActor
final class AIProviderStore: ObservableObject {
    static let shared = AIProviderStore()

    @Published private(set) var providers: [AIProviderConfig] = []
    @Published var defaults: AIDefaultModelSelection = .empty

    private let fileManager: FileManager
    private let defaultsStore: UserDefaults
    private let storageURL: URL
    private let apiKeysURL: URL

    init(
        fileManager: FileManager = .default,
        defaultsStore: UserDefaults = .standard,
        storageURL: URL? = nil,
        apiKeysURL: URL? = nil
    ) {
        self.fileManager = fileManager
        self.defaultsStore = defaultsStore
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let dir = support.appendingPathComponent("Explorer", isDirectory: true)
            self.storageURL = dir.appendingPathComponent(AppPreferences.AI.providersFileName)
        }
        self.apiKeysURL = apiKeysURL
            ?? self.storageURL
                .deletingLastPathComponent()
                .appendingPathComponent(AppPreferences.AI.apiKeysFileName)
        load()
    }

    // MARK: - CRUD

    @discardableResult
    func addProvider(
        kind: AIProviderKind,
        displayName: String? = nil,
        baseURL: String? = nil,
        apiKey: String? = nil,
        setAsDefault: Bool = false
    ) -> UUID {
        var provider = AIProviderPresets.makeProvider(kind: kind)
        let trimmedName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedName.isEmpty {
            provider.displayName = trimmedName
        }
        let trimmedURL = baseURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedURL.isEmpty {
            provider.baseURL = trimmedURL
        }
        if kind.requiresAPIKey {
            provider.apiKeyRef = provider.id.uuidString
        }
        providers.append(provider)
        persistProviders()

        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if kind.requiresAPIKey, !trimmedKey.isEmpty {
            try? setAPIKey(trimmedKey, for: provider.id)
        }

        if setAsDefault {
            setDefaultProvider(id: provider.id)
        } else {
            ensureDefaultIfNeeded()
        }
        return provider.id
    }

    /// 将供应商设为默认：若全局默认已指向该供应商下的模型则保留，否则落到其首个模型。
    func setDefaultProvider(id: UUID) {
        guard let provider = providers.first(where: { $0.id == id }) else { return }
        if let global = defaults.global,
           global.providerID == id,
           lookup(global) != nil {
            return
        }
        guard let model = provider.models.first else {
            defaults.global = nil
            persistDefaults()
            return
        }
        setDefault(.global, to: AIModelRef(providerID: id, modelConfigID: model.id))
    }

    func clearDefaultProvider(id: UUID) {
        guard defaults.global?.providerID == id else { return }
        defaults.global = nil
        persistDefaults()
        ensureDefaultIfNeeded()
    }

    func setDefaultModel(providerID: UUID, modelConfigID: UUID) {
        setDefault(.global, to: AIModelRef(providerID: providerID, modelConfigID: modelConfigID))
    }

    func clearDefaultModel(providerID: UUID, modelConfigID: UUID) {
        let ref = AIModelRef(providerID: providerID, modelConfigID: modelConfigID)
        guard defaults.global == ref else { return }
        defaults.global = nil
        persistDefaults()
        ensureDefaultIfNeeded()
    }

    func isDefaultProvider(_ id: UUID) -> Bool {
        defaults.global?.providerID == id
    }

    func isDefaultModel(providerID: UUID, modelConfigID: UUID) -> Bool {
        defaults.global == AIModelRef(providerID: providerID, modelConfigID: modelConfigID)
    }

    func updateProvider(_ provider: AIProviderConfig) {
        guard let index = providers.firstIndex(where: { $0.id == provider.id }) else { return }
        providers[index] = provider
        persistProviders()
        pruneInvalidDefaults()
    }

    func moveProviders(fromOffsets source: IndexSet, toOffset destination: Int) {
        providers.move(fromOffsets: source, toOffset: destination)
        persistProviders()
    }

    /// 按 `modelID` 去重追加模型；已存在的与入参批次内重复项均跳过。
    func addModels(_ models: [AIModelConfig], to providerID: UUID) {
        guard let index = providers.firstIndex(where: { $0.id == providerID }) else { return }
        var next = providers[index]
        var seen = Set(next.models.map(\.modelID))
        var fresh: [AIModelConfig] = []
        for model in models {
            if seen.insert(model.modelID).inserted {
                fresh.append(model)
            }
        }
        guard !fresh.isEmpty else { return }
        next.models.append(contentsOf: fresh)
        providers[index] = next
        persistProviders()
        ensureDefaultIfNeeded()
    }

    func removeModel(modelConfigID: UUID, from providerID: UUID) {
        guard let index = providers.firstIndex(where: { $0.id == providerID }) else { return }
        var next = providers[index]
        let before = next.models.count
        next.models.removeAll { $0.id == modelConfigID }
        guard next.models.count != before else { return }
        providers[index] = next
        persistProviders()
        pruneInvalidDefaults()
        ensureDefaultIfNeeded()
    }

    func removeProvider(id: UUID) {
        guard let provider = providers.first(where: { $0.id == id }) else { return }
        if let ref = provider.apiKeyRef {
            try? AIAPIKeyStore.deleteAPIKey(account: ref, fileURL: apiKeysURL)
        }
        providers.removeAll { $0.id == id }
        persistProviders()
        pruneInvalidDefaults()
    }

    func setEnabled(id: UUID, enabled: Bool) {
        guard let index = providers.firstIndex(where: { $0.id == id }) else { return }
        providers[index].enabled = enabled
        persistProviders()
    }

    func setAPIKey(_ key: String, for providerID: UUID) throws {
        guard let index = providers.firstIndex(where: { $0.id == providerID }) else { return }
        let account = providers[index].apiKeyRef ?? providerID.uuidString
        providers[index].apiKeyRef = account
        try AIAPIKeyStore.saveAPIKey(key, account: account, fileURL: apiKeysURL)
        persistProviders()
    }

    func apiKey(for providerID: UUID) -> String? {
        guard let provider = providers.first(where: { $0.id == providerID }),
              let account = provider.apiKeyRef
        else { return nil }
        return AIAPIKeyStore.loadAPIKey(account: account, fileURL: apiKeysURL)
    }

    func hasAPIKey(for providerID: UUID) -> Bool {
        guard let key = apiKey(for: providerID) else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Defaults

    func setDefault(_ slot: AIDefaultSlot, to ref: AIModelRef?) {
        switch slot {
        case .global: defaults.global = ref
        case .vision: defaults.vision = ref
        case .code: defaults.code = ref
        case .longContext: defaults.longContext = ref
        }
        persistDefaults()
    }

    func resolvedModel(for slot: AIDefaultSlot) -> (AIProviderConfig, AIModelConfig)? {
        let preferred: AIModelRef?
        switch slot {
        case .global: preferred = defaults.global
        case .vision: preferred = defaults.vision
        case .code: preferred = defaults.code
        case .longContext: preferred = defaults.longContext
        }
        if let preferred, let pair = lookup(preferred) {
            return pair
        }
        if slot != .global, let global = defaults.global, let pair = lookup(global) {
            return pair
        }
        return firstEnabledModel()
    }

    func lookup(_ ref: AIModelRef) -> (AIProviderConfig, AIModelConfig)? {
        guard let provider = providers.first(where: { $0.id == ref.providerID && $0.enabled }),
              let model = provider.models.first(where: { $0.id == ref.modelConfigID })
        else { return nil }
        return (provider, model)
    }

    func allModelOptions() -> [(provider: AIProviderConfig, model: AIModelConfig)] {
        providers
            .filter(\.enabled)
            .flatMap { provider in provider.models.map { (provider, $0) } }
    }

    // MARK: - Persistence

    private struct FilePayload: Codable {
        var providers: [AIProviderConfig]
    }

    func load() {
        ensureDirectory()
        if let data = try? Data(contentsOf: storageURL),
           let payload = try? JSONDecoder().decode(FilePayload.self, from: data) {
            providers = payload.providers
        } else {
            providers = []
        }

        if let data = defaultsStore.data(forKey: AppPreferences.AI.defaultModels),
           let decoded = try? JSONDecoder().decode(AIDefaultModelSelection.self, from: data) {
            defaults = decoded
        } else {
            defaults = .empty
        }
        pruneInvalidDefaults()
        ensureDefaultIfNeeded()
    }

    private func persistProviders() {
        ensureDirectory()
        let payload = FilePayload(providers: providers)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: storageURL, options: [.atomic])
        objectWillChange.send()
    }

    private func persistDefaults() {
        guard let data = try? JSONEncoder().encode(defaults) else { return }
        defaultsStore.set(data, forKey: AppPreferences.AI.defaultModels)
        objectWillChange.send()
    }

    private func ensureDirectory() {
        let dir = storageURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private func pruneInvalidDefaults() {
        var next = defaults
        if let global = next.global, lookup(global) == nil { next.global = nil }
        if let vision = next.vision, lookup(vision) == nil { next.vision = nil }
        if let code = next.code, lookup(code) == nil { next.code = nil }
        if let longContext = next.longContext, lookup(longContext) == nil { next.longContext = nil }
        if next != defaults {
            defaults = next
            persistDefaults()
        }
    }

    private func ensureDefaultIfNeeded() {
        guard defaults.global == nil, let first = firstEnabledModel() else { return }
        defaults.global = AIModelRef(providerID: first.0.id, modelConfigID: first.1.id)
        persistDefaults()
    }

    private func firstEnabledModel() -> (AIProviderConfig, AIModelConfig)? {
        for provider in providers where provider.enabled {
            if let model = provider.models.first {
                return (provider, model)
            }
        }
        return nil
    }
}

enum AIDefaultSlot: String, CaseIterable, Identifiable {
    case global
    case vision
    case code
    case longContext

    var id: String { rawValue }
}
