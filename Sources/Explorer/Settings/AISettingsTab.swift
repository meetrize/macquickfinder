import AppKit
import SwiftUI

struct AISettingsTab: View {
    @ObservedObject private var store = AIProviderStore.shared
    @ObservedObject private var usage = AIUsageStore.shared
    @ObservedObject private var chat = AIChatController.shared
    @ObservedObject private var skills = SkillStore.shared
    @State private var selectedProviderID: UUID?
    @State private var apiKeyDraft = ""
    @State private var isAPIKeyVisible = false
    @State private var isTesting = false
    @State private var testMessage: String?
    @State private var testSucceeded: Bool?
    @State private var customModelID = ""
    @State private var customModelName = ""
    @State private var cliInstallMessage: String?
    @State private var cliInstallSucceeded: Bool?
    @State private var discoveredModels: [RemoteAIModel] = []
    @State private var selectedNewModelIDs: Set<String> = []
    @State private var isFetchingModels = false
    @State private var fetchModelsMessage: String?
    @State private var fetchModelsSucceeded: Bool?
    @State private var skillHubQuery = ""
    @State private var skillHubResults: [SkillManifest] = []
    @State private var skillHubBusy = false
    @State private var skillHubMessage: String?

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
                    installedModelsSection(provider)
                    discoverModelsSection(provider)
                    manualAddModelSection(provider)
                }
                defaultsSection
                chatModeSettingsSection
                actionApprovalSection
                localActionsSection
                skillsSection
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
            if let provider = selectedProvider, !provider.kind.requiresAPIKey {
                Task { await fetchModels(for: provider) }
            }
        }
        .onChange(of: selectedProviderID) { _ in
            syncAPIKeyDraft()
            isAPIKeyVisible = false
            testMessage = nil
            testSucceeded = nil
            clearDiscoveredModels()
            if let provider = selectedProvider, !provider.kind.requiresAPIKey {
                Task { await fetchModels(for: provider) }
            }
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
                HStack(spacing: 8) {
                    KeyEquivalentAPIKeyField(
                        text: $apiKeyDraft,
                        isVisible: isAPIKeyVisible,
                        placeholder: L10n.Settings.AI.apiKey,
                        onSubmit: { saveAPIKey(for: provider) }
                    )
                    .frame(maxWidth: .infinity, minHeight: 22)

                    Button {
                        // 切到明文前确保草稿有已保存的 Key，否则眼睛看不到内容。
                        if !isAPIKeyVisible, apiKeyDraft.isEmpty,
                           let saved = store.apiKey(for: provider.id) {
                            apiKeyDraft = saved
                        }
                        isAPIKeyVisible.toggle()
                    } label: {
                        Image(systemName: isAPIKeyVisible ? "eye.slash" : "eye")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(isAPIKeyVisible ? L10n.Settings.AI.hideAPIKey : L10n.Settings.AI.showAPIKey)
                }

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

    // MARK: - Models

    @ViewBuilder
    private func installedModelsSection(_ provider: AIProviderConfig) -> some View {
        Section {
            if provider.models.isEmpty {
                Text(L10n.Settings.AI.modelsEmpty)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(provider.models) { model in
                    installedModelRow(model, providerID: provider.id)
                }
            }
        } header: {
            Text(L10n.Settings.AI.modelsSection)
        } footer: {
            Text(L10n.Settings.AI.modelsFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func installedModelRow(_ model: AIModelConfig, providerID: UUID) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.displayName)
                    .font(.body.weight(.medium))
                Text(model.modelID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                capabilityChips(model.capabilities)
            }
            Spacer(minLength: 8)
            Button(role: .destructive) {
                store.removeModel(modelConfigID: model.id, from: providerID)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L10n.Settings.AI.removeModel)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func discoverModelsSection(_ provider: AIProviderConfig) -> some View {
        let addedIDs = Set(provider.models.map(\.modelID))
        let available = discoveredModels.filter { !addedIDs.contains($0.modelID) }
        let alreadyCount = discoveredModels.count - available.count

        Section {
            HStack(spacing: 10) {
                Button {
                    Task { await fetchModels(for: provider) }
                } label: {
                    if isFetchingModels {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(L10n.Settings.AI.fetchModels, systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(isFetchingModels)

                if let fetchModelsMessage {
                    Text(fetchModelsMessage)
                        .font(.caption)
                        .foregroundStyle(fetchModelsSucceeded == true ? Color.secondary : Color.red)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }

            if discoveredModels.isEmpty && fetchModelsSucceeded == true {
                Text(L10n.Settings.AI.fetchModelsEmpty)
                    .foregroundStyle(.secondary)
            } else if !discoveredModels.isEmpty && available.isEmpty {
                Label(
                    L10n.Settings.AI.discoveredAllAdded(discoveredModels.count),
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.secondary)
            } else if !available.isEmpty {
                ForEach(available) { remote in
                    availableDiscoveredModelRow(remote)
                }

                HStack {
                    Button(L10n.Settings.AI.selectAllDiscovered) {
                        selectedNewModelIDs = Set(available.map(\.modelID))
                    }
                    .disabled(available.allSatisfy { selectedNewModelIDs.contains($0.modelID) })

                    Button(L10n.Settings.AI.clearDiscoveredSelection) {
                        selectedNewModelIDs.removeAll()
                    }
                    .disabled(selectedNewModelIDs.isEmpty)

                    Spacer()

                    Button(L10n.Settings.AI.addSelectedModels) {
                        addSelectedDiscoveredModels(to: provider)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedNewModelIDs.isEmpty)
                }

                if alreadyCount > 0 {
                    Text(L10n.Settings.AI.discoveredSkippedAdded(alreadyCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.Settings.AI.discoveredModelsHeader)
        } footer: {
            Text(L10n.Settings.AI.fetchModelsFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func availableDiscoveredModelRow(_ remote: RemoteAIModel) -> some View {
        Toggle(isOn: Binding(
            get: { selectedNewModelIDs.contains(remote.modelID) },
            set: { isOn in
                if isOn {
                    selectedNewModelIDs.insert(remote.modelID)
                } else {
                    selectedNewModelIDs.remove(remote.modelID)
                }
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(remote.displayName)
                    .font(.body)
                Text(remote.modelID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.checkbox)
    }

    @ViewBuilder
    private func manualAddModelSection(_ provider: AIProviderConfig) -> some View {
        Section {
            TextField(L10n.Settings.AI.customModelID, text: $customModelID)
                .textFieldStyle(.roundedBorder)
            TextField(L10n.Settings.AI.customModelName, text: $customModelName)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(L10n.Settings.AI.addModel) {
                    addCustomModel(to: provider)
                }
                .disabled(customModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text(L10n.Settings.AI.manualAddSection)
        } footer: {
            Text(L10n.Settings.AI.manualAddFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func capabilityChips(_ caps: [AIModelCapability]) -> some View {
        if !caps.isEmpty {
            HStack(spacing: 4) {
                ForEach(caps, id: \.self) { cap in
                    Text(cap.rawValue)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                }
            }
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

    private var chatModeSettingsSection: some View {
        Section {
            Picker(
                L10n.Settings.AI.chatModeSwitchStyle,
                selection: Binding(
                    get: { chat.autoSwitchChatMode },
                    set: { chat.autoSwitchChatMode = $0 }
                )
            ) {
                Text(L10n.Settings.AI.chatModeManual).tag(false)
                Text(L10n.Settings.AI.chatModeAuto).tag(true)
            }
            .pickerStyle(.segmented)
        } header: {
            Text(L10n.Settings.AI.chatModeSection)
        } footer: {
            Text(L10n.Settings.AI.autoSwitchChatModeFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionApprovalSection: some View {
        Section {
            Toggle(
                L10n.Settings.AI.requireActionApproval,
                isOn: Binding(
                    get: { chat.requireActionApproval },
                    set: { chat.requireActionApproval = $0 }
                )
            )
        } header: {
            Text(L10n.Settings.AI.actionApprovalSection)
        } footer: {
            Text(L10n.Settings.AI.requireActionApprovalFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var skillsSection: some View {
        Section {
            Picker(L10n.Settings.AI.skillMatchMode, selection: $skills.matchMode) {
                ForEach(SkillMatchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            if skills.matchMode == .auto {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(L10n.Settings.AI.skillAutoConfidence): \(Int(skills.autoConfidence * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { skills.autoConfidence },
                            set: { skills.autoConfidence = min(0.95, max(0.4, $0)) }
                        ),
                        in: 0.4...0.95,
                        step: 0.05
                    )
                }
            }

            if skills.installed.isEmpty {
                Text(L10n.Settings.AI.skillInstalledEmpty)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(skills.installed) { skill in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(skill.name)
                                .font(.body.weight(.medium))
                            Spacer(minLength: 0)
                            Text(skillSourceLabel(skill.installState))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(skill.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        if let pageURL = skill.hubPageURL {
                            Button {
                                NSWorkspace.shared.open(pageURL)
                            } label: {
                                Label(L10n.AI.Skills.viewOnHub, systemImage: "safari")
                                    .font(.caption2)
                            }
                            .buttonStyle(.link)
                            .help(pageURL.absoluteString)
                        }
                        HStack {
                            Toggle(
                                L10n.Settings.AI.skillBlacklist,
                                isOn: Binding(
                                    get: { skills.blacklistIDs.contains(skill.id) },
                                    set: { skills.setBlacklisted(skill.id, blacklisted: $0) }
                                )
                            )
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            Spacer(minLength: 0)
                            Button(L10n.Settings.AI.skillUninstall) {
                                try? skills.uninstall(id: skill.id)
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack {
                TextField(L10n.Settings.AI.skillHubSearch, text: $skillHubQuery)
                Button(L10n.Settings.AI.skillHubSearch) {
                    Task { await searchSkillHub() }
                }
                .disabled(
                    skillHubBusy
                        || skillHubQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if let skillHubMessage {
                Text(skillHubMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(skillHubResults.prefix(12)) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.callout.weight(.medium))
                        Text(item.description)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        if let pageURL = item.hubPageURL {
                            Button {
                                NSWorkspace.shared.open(pageURL)
                            } label: {
                                Label(L10n.AI.Skills.viewOnHub, systemImage: "safari")
                                    .font(.caption2)
                            }
                            .buttonStyle(.link)
                        }
                    }
                    Spacer(minLength: 0)
                    Button(L10n.Settings.AI.skillHubInstall) {
                        Task { await installFromSkillHub(item) }
                    }
                    .controlSize(.small)
                    .disabled(skillHubBusy)
                }
            }
        } header: {
            Text(L10n.Settings.AI.skillsSection)
        } footer: {
            Text(L10n.Settings.AI.skillsFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func skillSourceLabel(_ state: SkillInstallState) -> String {
        switch state {
        case .builtin: return L10n.Settings.AI.skillSourceBuiltin
        case .installed: return L10n.Settings.AI.skillSourceInstalled
        case .catalogOnly: return L10n.Settings.AI.skillSourceCatalog
        }
    }

    @MainActor
    private func searchSkillHub() async {
        let keyword = skillHubQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        skillHubBusy = true
        skillHubMessage = nil
        defer { skillHubBusy = false }
        do {
            skillHubResults = try await skills.searchSkillHub(keyword: keyword)
            if skillHubResults.isEmpty {
                skillHubMessage = L10n.Settings.AI.skillInstalledEmpty
            }
        } catch {
            skillHubMessage = error.localizedDescription
            skillHubResults = []
        }
    }

    @MainActor
    private func installFromSkillHub(_ item: SkillManifest) async {
        skillHubBusy = true
        skillHubMessage = nil
        defer { skillHubBusy = false }
        do {
            let slug = item.hubSlug ?? item.slug
            _ = try await skills.installFromSkillHub(slug: slug)
            skillHubMessage = L10n.Settings.AI.skillHubInstallSuccess
        } catch {
            skillHubMessage = error.localizedDescription
        }
    }

    private var localActionsSection: some View {
        Section {
            ForEach(AIActionCatalog.entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(entry.op.rawValue)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        if entry.isDestructive {
                            Text(L10n.Settings.AI.localActionsDestructive)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(Color.orange.opacity(0.15))
                                )
                        }
                        Spacer(minLength: 0)
                    }
                    Text(AIActionCatalog.summary(for: entry.op))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(L10n.Settings.AI.localActionsFields(entry.fields))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(L10n.Settings.AI.localActionsSection)
        } footer: {
            Text(L10n.Settings.AI.localActionsFooter)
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
            isAPIKeyVisible = false
            return
        }
        // 回填已保存 Key：掩码模式下显示为 •••，点眼睛可看明文；支持 ⌘V 覆盖。
        apiKeyDraft = store.apiKey(for: provider.id) ?? ""
        isAPIKeyVisible = false
    }

    private func saveAPIKey(for provider: AIProviderConfig) {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try store.setAPIKey(trimmed, for: provider.id)
            apiKeyDraft = trimmed
            isAPIKeyVisible = false
            testMessage = L10n.Settings.AI.apiKeySaved
            testSucceeded = true
            Task { await fetchModels(for: provider) }
        } catch {
            testMessage = error.localizedDescription
            testSucceeded = false
        }
    }

    private func addCustomModel(to provider: AIProviderConfig) {
        let modelID = customModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty else { return }
        let name = customModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        store.addModels(
            [
                AIModelConfig(
                    modelID: modelID,
                    displayName: name.isEmpty ? modelID : name,
                    capabilities: [.text]
                ),
            ],
            to: provider.id
        )
        customModelID = ""
        customModelName = ""
    }

    private func addSelectedDiscoveredModels(to provider: AIProviderConfig) {
        let toAdd = discoveredModels
            .filter { selectedNewModelIDs.contains($0.modelID) }
            .map {
                AIModelConfig(
                    modelID: $0.modelID,
                    displayName: $0.displayName,
                    capabilities: [.text]
                )
            }
        store.addModels(toAdd, to: provider.id)
        selectedNewModelIDs.removeAll()
    }

    private func clearDiscoveredModels() {
        discoveredModels = []
        selectedNewModelIDs = []
        fetchModelsMessage = nil
        fetchModelsSucceeded = nil
        isFetchingModels = false
    }

    private func fetchModels(for provider: AIProviderConfig) async {
        isFetchingModels = true
        fetchModelsMessage = nil
        fetchModelsSucceeded = nil
        defer { isFetchingModels = false }

        let draft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        var key = store.apiKey(for: provider.id)
        if provider.kind.requiresAPIKey, !draft.isEmpty {
            try? store.setAPIKey(draft, for: provider.id)
            key = draft
            apiKeyDraft = draft
            isAPIKeyVisible = false
        }

        let result = await AIModelCatalogFetcher.fetch(
            provider: provider,
            apiKey: provider.kind.requiresAPIKey ? key : nil
        )
        switch result {
        case .success(let models):
            discoveredModels = models
            let addedIDs = Set(provider.models.map(\.modelID))
            let availableIDs = Set(models.map(\.modelID).filter { !addedIDs.contains($0) })
            selectedNewModelIDs = selectedNewModelIDs.intersection(availableIDs)
            fetchModelsSucceeded = true
            if models.isEmpty {
                fetchModelsMessage = L10n.Settings.AI.fetchModelsEmpty
            } else if availableIDs.isEmpty {
                fetchModelsMessage = L10n.Settings.AI.discoveredAllAdded(models.count)
            } else {
                fetchModelsMessage = L10n.Settings.AI.fetchModelsSuccess(models.count, availableIDs.count)
            }
        case .failure(let error):
            discoveredModels = []
            selectedNewModelIDs = []
            fetchModelsSucceeded = false
            fetchModelsMessage = error.localizedDescription
        }
    }

    private func deleteProviders(at offsets: IndexSet) {
        let ids = offsets.map { store.providers[$0].id }
        for id in ids {
            store.removeProvider(id: id)
        }
        selectedProviderID = store.providers.first?.id
        syncAPIKeyDraft()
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
            apiKeyDraft = draft
            isAPIKeyVisible = false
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
