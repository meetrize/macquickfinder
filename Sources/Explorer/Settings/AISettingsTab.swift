import SwiftUI

struct AISettingsTab: View {
    @ObservedObject private var store = AIProviderStore.shared
    @ObservedObject private var usage = AIUsageStore.shared
    @State private var selectedProviderID: UUID?
    @State private var apiKeyDraft = ""
    @State private var isTesting = false
    @State private var testMessage: String?
    @State private var testSucceeded: Bool?
    @State private var customModelID = ""
    @State private var customModelName = ""
    @State private var cliInstallMessage: String?
    @State private var cliInstallSucceeded: Bool?

    private var selectedProvider: AIProviderConfig? {
        guard let selectedProviderID else { return store.providers.first }
        return store.providers.first { $0.id == selectedProviderID } ?? store.providers.first
    }

    var body: some View {
        ScrollView {
            Form {
                providersSection
                if let provider = selectedProvider {
                    providerDetailSection(provider)
                    modelsSection(provider)
                }
                defaultsSection
                usageSection
                toolsSection
            }
            .formStyle(.grouped)
            .padding()
        }
        .onAppear {
            if selectedProviderID == nil {
                selectedProviderID = store.providers.first?.id
            }
            syncAPIKeyDraft()
        }
        .onChange(of: selectedProviderID) { _ in
            syncAPIKeyDraft()
            testMessage = nil
            testSucceeded = nil
        }
    }

    // MARK: - Sections

    private var providersSection: some View {
        Section {
            if store.providers.isEmpty {
                Text(L10n.Settings.AI.emptyProviders)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.providers) { provider in
                    HStack {
                        Button {
                            selectedProviderID = provider.id
                        } label: {
                            HStack {
                                Image(systemName: selectedProviderID == provider.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedProviderID == provider.id ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(provider.displayName)
                                    Text(provider.kind.defaultDisplayName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !provider.enabled {
                                    Text(L10n.Settings.AI.disabledBadge)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Toggle("", isOn: Binding(
                            get: { provider.enabled },
                            set: { store.setEnabled(id: provider.id, enabled: $0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
                .onDelete(perform: deleteProviders)
            }

            Menu {
                ForEach(AIProviderKind.allCases) { kind in
                    Button(kind.defaultDisplayName) {
                        store.addProvider(kind: kind)
                        selectedProviderID = store.providers.last?.id
                        syncAPIKeyDraft()
                    }
                }
            } label: {
                Label(L10n.Settings.AI.addProvider, systemImage: "plus")
            }
        } header: {
            Text(L10n.Settings.AI.providersSection)
        } footer: {
            Text(L10n.Settings.AI.providersFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func providerDetailSection(_ provider: AIProviderConfig) -> some View {
        Section {
            TextField(L10n.Settings.AI.displayName, text: bindingDisplayName(provider))
            TextField(L10n.Settings.AI.baseURL, text: bindingBaseURL(provider))
                .textFieldStyle(.roundedBorder)

            if provider.kind.requiresAPIKey {
                SecureField(L10n.Settings.AI.apiKey, text: $apiKeyDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { saveAPIKey(for: provider) }

                HStack {
                    Button(L10n.Settings.AI.saveAPIKey) {
                        saveAPIKey(for: provider)
                    }
                    .disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && !store.hasAPIKey(for: provider.id))

                    if store.hasAPIKey(for: provider.id) {
                        Text(L10n.Settings.AI.apiKeySaved)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            } else {
                Text(L10n.Settings.AI.noAPIKeyNeeded)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    Task { await runConnectionTest(for: provider) }
                } label: {
                    if isTesting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(L10n.Settings.AI.testConnection)
                    }
                }
                .disabled(isTesting)

                if let testMessage {
                    Text(testMessage)
                        .font(.caption)
                        .foregroundStyle(testSucceeded == true ? Color.green : Color.red)
                        .lineLimit(3)
                }
            }

            Button(L10n.Settings.AI.removeProvider, role: .destructive) {
                let id = provider.id
                store.removeProvider(id: id)
                selectedProviderID = store.providers.first?.id
                syncAPIKeyDraft()
            }
        } header: {
            Text(L10n.Settings.AI.providerDetailSection)
        }
    }

    @ViewBuilder
    private func modelsSection(_ provider: AIProviderConfig) -> some View {
        Section {
            ForEach(provider.models) { model in
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.displayName)
                    Text(model.modelID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(capabilitySummary(model.capabilities))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }

            HStack {
                TextField(L10n.Settings.AI.customModelID, text: $customModelID)
                TextField(L10n.Settings.AI.customModelName, text: $customModelName)
                Button(L10n.Settings.AI.addModel) {
                    addCustomModel(to: provider)
                }
                .disabled(customModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text(L10n.Settings.AI.modelsSection)
        }
    }

    private var defaultsSection: some View {
        Section {
            defaultPicker(slot: .global, title: L10n.Settings.AI.defaultGlobal)
            defaultPicker(slot: .vision, title: L10n.Settings.AI.defaultVision)
            defaultPicker(slot: .code, title: L10n.Settings.AI.defaultCode)
            defaultPicker(slot: .longContext, title: L10n.Settings.AI.defaultLongContext)
        } header: {
            Text(L10n.Settings.AI.defaultsSection)
        } footer: {
            Text(L10n.Settings.AI.defaultsFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var usageSection: some View {
        Section {
            Text(L10n.Settings.AI.usageSummary(usage.totalRequests, usage.totalEstimatedTokens))
                .font(.system(size: 12))
            if usage.entries.isEmpty {
                Text(L10n.Settings.AI.usageEmpty)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(usage.entries.prefix(12)) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(entry.providerName) / \(entry.modelID)")
                                .font(.system(size: 12, weight: .medium))
                            Text(L10n.Settings.AI.usageRow(entry.requestCount, entry.estimatedTokens))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            Button(L10n.Settings.AI.usageReset, role: .destructive) {
                usage.reset()
            }
            .disabled(usage.entries.isEmpty)
        } header: {
            Text(L10n.Settings.AI.usageSection)
        } footer: {
            Text(L10n.Settings.AI.usageFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var toolsSection: some View {
        Section {
            Button(L10n.Settings.AI.installCLI) {
                do {
                    _ = try MeoFindCLIInstaller.install()
                    cliInstallSucceeded = true
                    cliInstallMessage = L10n.Settings.AI.installCLISuccess
                } catch {
                    cliInstallSucceeded = false
                    cliInstallMessage = error.localizedDescription
                }
            }
            if let cliInstallMessage {
                Text(cliInstallMessage)
                    .font(.caption)
                    .foregroundStyle(cliInstallSucceeded == true ? Color.green : Color.red)
            }
        } header: {
            Text(L10n.Settings.AI.toolsSection)
        } footer: {
            Text(L10n.Settings.AI.installCLIFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private func defaultPicker(slot: AIDefaultSlot, title: String) -> some View {
        let options = store.allModelOptions()
        let current: AIModelRef? = {
            switch slot {
            case .global: return store.defaults.global
            case .vision: return store.defaults.vision
            case .code: return store.defaults.code
            case .longContext: return store.defaults.longContext
            }
        }()

        return Picker(title, selection: Binding(
            get: {
                current.map { "\($0.providerID.uuidString)/\($0.modelConfigID.uuidString)" } ?? ""
            },
            set: { raw in
                if raw.isEmpty {
                    store.setDefault(slot, to: nil)
                    return
                }
                let parts = raw.split(separator: "/")
                guard parts.count == 2,
                      let providerID = UUID(uuidString: String(parts[0])),
                      let modelID = UUID(uuidString: String(parts[1]))
                else { return }
                store.setDefault(slot, to: AIModelRef(providerID: providerID, modelConfigID: modelID))
            }
        )) {
            Text(L10n.Settings.AI.defaultNone).tag("")
            ForEach(options, id: \.model.id) { pair in
                let tag = "\(pair.provider.id.uuidString)/\(pair.model.id.uuidString)"
                Text("\(pair.provider.displayName) / \(pair.model.displayName)").tag(tag)
            }
        }
    }

    private func bindingDisplayName(_ provider: AIProviderConfig) -> Binding<String> {
        Binding(
            get: { provider.displayName },
            set: { newValue in
                var next = provider
                next.displayName = newValue
                store.updateProvider(next)
            }
        )
    }

    private func bindingBaseURL(_ provider: AIProviderConfig) -> Binding<String> {
        Binding(
            get: { provider.baseURL },
            set: { newValue in
                var next = provider
                next.baseURL = newValue
                store.updateProvider(next)
            }
        )
    }

    private func syncAPIKeyDraft() {
        guard let provider = selectedProvider, provider.kind.requiresAPIKey else {
            apiKeyDraft = ""
            return
        }
        // 不回填明文到界面；仅在用户新输入时写入。
        apiKeyDraft = ""
    }

    private func saveAPIKey(for provider: AIProviderConfig) {
        do {
            try store.setAPIKey(apiKeyDraft, for: provider.id)
            apiKeyDraft = ""
            testMessage = L10n.Settings.AI.apiKeySaved
            testSucceeded = true
        } catch {
            testMessage = error.localizedDescription
            testSucceeded = false
        }
    }

    private func addCustomModel(to provider: AIProviderConfig) {
        let modelID = customModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty else { return }
        let name = customModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = provider
        next.models.append(
            AIModelConfig(
                modelID: modelID,
                displayName: name.isEmpty ? modelID : name,
                capabilities: [.text]
            )
        )
        store.updateProvider(next)
        customModelID = ""
        customModelName = ""
    }

    private func deleteProviders(at offsets: IndexSet) {
        let ids = offsets.map { store.providers[$0].id }
        for id in ids {
            store.removeProvider(id: id)
        }
        selectedProviderID = store.providers.first?.id
        syncAPIKeyDraft()
    }

    private func capabilitySummary(_ caps: [AIModelCapability]) -> String {
        caps.map(\.rawValue).joined(separator: ", ")
    }

    private func runConnectionTest(for provider: AIProviderConfig) async {
        isTesting = true
        testMessage = nil
        testSucceeded = nil
        defer { isTesting = false }

        let draft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        var key = store.apiKey(for: provider.id)
        if provider.kind.requiresAPIKey, !draft.isEmpty {
            try? store.setAPIKey(draft, for: provider.id)
            key = draft
            apiKeyDraft = ""
        }
        let result = await AIConnectionTester.test(
            provider: provider,
            apiKey: provider.kind.requiresAPIKey ? key : nil
        )
        applyTestResult(result)
    }

    private func applyTestResult(_ result: AIConnectionTestResult) {
        switch result {
        case .success(let message):
            testSucceeded = true
            testMessage = message
        case .failure(let message):
            testSucceeded = false
            testMessage = message
        }
    }
}
