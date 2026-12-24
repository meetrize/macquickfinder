import AppKit
import SwiftUI

private enum AISettingsSection: String, CaseIterable, Identifiable, Hashable {
    case providers
    case conversation
    case workflowRules
    case localActions
    case skills
    case webResearch
    case usageTools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .providers: return L10n.Settings.AI.Section.providers
        case .conversation: return L10n.Settings.AI.Section.conversation
        case .workflowRules: return L10n.Settings.AI.Section.workflowRules
        case .localActions: return L10n.Settings.AI.Section.localActions
        case .skills: return L10n.Settings.AI.Section.skills
        case .webResearch: return L10n.Settings.AI.Section.webResearch
        case .usageTools: return L10n.Settings.AI.Section.usageTools
        }
    }

    var systemImage: String {
        switch self {
        case .providers: return "server.rack"
        case .conversation: return "bubble.left.and.bubble.right"
        case .workflowRules: return "point.3.connected.trianglepath.dotted"
        case .localActions: return "hammer"
        case .skills: return "puzzlepiece.extension"
        case .webResearch: return "globe"
        case .usageTools: return "chart.bar"
        }
    }
}

struct AISettingsTab: View {
    @ObservedObject private var store = AIProviderStore.shared
    @ObservedObject private var usage = AIUsageStore.shared
    @ObservedObject private var chat = AIChatController.shared
    @ObservedObject private var skills = SkillStore.shared
    @ObservedObject private var webResearch = WebResearchStore.shared
    @ObservedObject private var workflowRules = AIWorkflowRuleStore.shared
    @State private var selectedSection: AISettingsSection = .providers
    @State private var selectedProviderID: UUID?
    @State private var selectedWorkflowRuleID: UUID?
    @State private var workflowMatchProbe = ""
    @State private var workflowMatchPreview: [AIWorkflowRuleMatch] = []
    @State private var cliInstallMessage: String?
    @State private var cliInstallSucceeded: Bool?
    @State private var skillHubQuery = ""
    @State private var skillHubResults: [SkillManifest] = []
    @State private var skillHubBusy = false
    @State private var skillHubMessage: String?
    @State private var doctorBusy = false
    @State private var resetMemoryMessage: String?
    @State private var yuanbaoSecretIDDraft = YuanbaoCredentialsStore.loadSecretID() ?? ""
    @State private var yuanbaoSecretKeyDraft = YuanbaoCredentialsStore.loadSecretKey() ?? ""
    @State private var yuanbaoStatusMessage: String?
    @State private var yuanbaoTestBusy = false

    /// 用 `sheet(item:)` + 快照，避免 `isPresented` + `if let` 在 List 行按钮上卡死。
    @State private var providerEditorItem: ProviderEditorSheetItem?
    @State private var addModelProviderID: ProviderSheetTarget?
    @State private var fetchModelsItem: FetchModelsSheetItem?

    private var selectedProvider: AIProviderConfig? {
        guard let selectedProviderID else { return store.providers.first }
        return store.providers.first { $0.id == selectedProviderID } ?? store.providers.first
    }

    var body: some View {
        HStack(spacing: 0) {
            sectionSidebar
                .frame(width: 168)
            Divider()
            sectionDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if selectedProviderID == nil {
                selectedProviderID = store.providers.first?.id
            }
        }
        .sheet(item: $providerEditorItem) { item in
            AIProviderEditorSheet(
                mode: item.mode,
                initialAPIKey: item.initialAPIKey,
                initiallyDefault: item.initiallyDefault
            ) { kind, name, url, key, asDefault in
                switch item.mode {
                case .add:
                    let id = store.addProvider(
                        kind: kind,
                        displayName: name,
                        baseURL: url,
                        apiKey: key,
                        setAsDefault: asDefault
                    )
                    selectedProviderID = id
                case .edit(let provider):
                    var next = provider
                    next.displayName = name
                    next.baseURL = url
                    store.updateProvider(next)
                    if provider.kind.requiresAPIKey,
                       let key,
                       !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        try? store.setAPIKey(key, for: provider.id)
                    }
                    if asDefault {
                        store.setDefaultProvider(id: provider.id)
                    } else if store.isDefaultProvider(provider.id) {
                        store.clearDefaultProvider(id: provider.id)
                    }
                }
            }
        }
        .sheet(item: $addModelProviderID) { target in
            AIAddModelSheet { modelID, displayName, asDefault in
                let model = AIModelConfig(
                    modelID: modelID,
                    displayName: displayName,
                    capabilities: [.text]
                )
                store.addModels([model], to: target.id)
                if asDefault, let added = store.providers.first(where: { $0.id == target.id })?
                    .models.first(where: { $0.modelID == modelID }) {
                    store.setDefaultModel(providerID: target.id, modelConfigID: added.id)
                }
            }
        }
        .sheet(item: $fetchModelsItem) { item in
            AIFetchModelsSheet(
                provider: item.provider,
                apiKey: item.apiKey
            ) { models in
                store.addModels(models, to: item.provider.id)
            }
        }
    }

    // MARK: - Nested section navigation

    private var sectionSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Settings.AI.Section.sidebarTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)

            List(selection: $selectedSection) {
                ForEach(AISettingsSection.allCases) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .listStyle(.sidebar)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var sectionDetail: some View {
        switch selectedSection {
        case .providers:
            providerModelBrowser
                .padding(12)
        case .conversation:
            ScrollView {
                Form {
                    specializedDefaultsSection
                    chatModeSettingsSection
                    actionApprovalSection
                    taskAcceptanceSection
                }
                .formStyle(.grouped)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        case .workflowRules:
            ScrollView {
                Form {
                    workflowRulesPrefsSection
                    workflowRulesListSection
                    workflowRulesMatchTestSection
                    workflowRulesSnapshotsSection
                }
                .formStyle(.grouped)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        case .localActions:
            ScrollView {
                Form {
                    localActionsSection
                }
                .formStyle(.grouped)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        case .skills:
            ScrollView {
                Form {
                    skillsSection
                }
                .formStyle(.grouped)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        case .webResearch:
            ScrollView {
                Form {
                    webResearchSection
                }
                .formStyle(.grouped)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .task {
                if webResearch.doctorReport.status == .unknown {
                    await refreshDoctor()
                }
            }
        case .usageTools:
            ScrollView {
                Form {
                    usageSection
                    toolsSection
                }
                .formStyle(.grouped)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Two-pane browser

    private var providerModelBrowser: some View {
        HStack(alignment: .top, spacing: 12) {
            providerColumn
                .frame(minWidth: 240, idealWidth: 280, maxWidth: 320)
            modelsColumn
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var providerColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.Settings.AI.providersColumn)
                    .font(.headline)
                Spacer()
                Button {
                    presentProviderEditor(.add)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help(L10n.Settings.AI.addProvider)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if store.providers.isEmpty {
                Text(L10n.Settings.AI.emptyProviders)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding()
            } else {
                List(selection: $selectedProviderID) {
                    ForEach(store.providers) { provider in
                        providerRow(provider)
                            .tag(provider.id)
                            .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                    }
                    .onMove(perform: moveProviders)
                    .onDelete(perform: deleteProviders)
                }
                .listStyle(.sidebar)

                Text(L10n.Settings.AI.reorderProvidersHint)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func providerRow(_ provider: AIProviderConfig) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(provider.displayName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if store.isDefaultProvider(provider.id) {
                        Text(L10n.Settings.AI.defaultBadge)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                Text(provider.kind.defaultDisplayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            Toggle("", isOn: Binding(
                get: { store.isDefaultProvider(provider.id) },
                set: { isOn in
                    if isOn {
                        store.setDefaultProvider(id: provider.id)
                    } else {
                        store.clearDefaultProvider(id: provider.id)
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .help(L10n.Settings.AI.setAsDefault)

            Button {
                selectedProviderID = provider.id
                presentProviderEditor(.edit(provider))
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help(L10n.Settings.AI.editProvider)

            Button {
                store.removeProvider(id: provider.id)
                selectedProviderID = store.providers.first?.id
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L10n.Settings.AI.removeProvider)
        }
    }

    private var modelsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.Settings.AI.modelsColumn)
                    .font(.headline)
                Spacer()
                if let provider = selectedProvider {
                    Button {
                        presentFetchModels(for: provider)
                    } label: {
                        Label(L10n.Settings.AI.fetchModels, systemImage: "arrow.triangle.2.circlepath")
                    }
                    .controlSize(.small)

                    Button {
                        presentAddModel(for: provider.id)
                    } label: {
                        Label(L10n.Settings.AI.addModel, systemImage: "plus")
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if let provider = selectedProvider {
                if provider.models.isEmpty {
                    Text(L10n.Settings.AI.modelsEmpty)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .padding()
                } else {
                    List {
                        ForEach(provider.models) { model in
                            modelRow(model, providerID: provider.id)
                        }
                    }
                    .listStyle(.inset)
                }
            } else {
                Text(L10n.Settings.AI.selectProviderHint)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding()
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func modelRow(_ model: AIModelConfig, providerID: UUID) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(model.displayName)
                        .font(.body.weight(.medium))
                    if store.isDefaultModel(providerID: providerID, modelConfigID: model.id) {
                        Text(L10n.Settings.AI.defaultBadge)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                Text(model.modelID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                capabilityChips(model.capabilities)
            }
            Spacer(minLength: 8)
            Toggle(L10n.Settings.AI.setAsDefault, isOn: Binding(
                get: { store.isDefaultModel(providerID: providerID, modelConfigID: model.id) },
                set: { isOn in
                    if isOn {
                        store.setDefaultModel(providerID: providerID, modelConfigID: model.id)
                    } else {
                        store.clearDefaultModel(providerID: providerID, modelConfigID: model.id)
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .help(L10n.Settings.AI.setAsDefault)

            Button(role: .destructive) {
                store.removeModel(modelConfigID: model.id, from: providerID)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L10n.Settings.AI.removeModel)
        }
        .padding(.vertical, 2)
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

    // MARK: - Remaining sections

    private var specializedDefaultsSection: some View {
        Section {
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
            Toggle(
                L10n.Settings.AI.requireFileOpApproval,
                isOn: Binding(
                    get: { chat.requireFileOpApproval },
                    set: { chat.requireFileOpApproval = $0 }
                )
            )
        } header: {
            Text(L10n.Settings.AI.actionApprovalSection)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Settings.AI.requireActionApprovalFooter)
                Text(L10n.Settings.AI.requireFileOpApprovalFooter)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var taskAcceptanceSection: some View {
        Section {
            Toggle(
                L10n.Settings.AI.taskAcceptanceEnabled,
                isOn: Binding(
                    get: { chat.taskAcceptanceEnabled },
                    set: { chat.taskAcceptanceEnabled = $0 }
                )
            )
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.Settings.AI.taskAcceptanceMaxRounds)
                    Spacer(minLength: 8)
                    Text("\(chat.taskAcceptanceMaxRounds)")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(
                            "\(L10n.Settings.AI.taskAcceptanceMaxRounds): \(chat.taskAcceptanceMaxRounds)"
                        )
                }
                Slider(
                    value: Binding(
                        get: { Double(chat.taskAcceptanceMaxRounds) },
                        set: { chat.taskAcceptanceMaxRounds = Int($0.rounded()) }
                    ),
                    in: 1...Double(AIChatController.maxConfigurableVerifyRounds),
                    step: 1
                )
                Text(L10n.Settings.AI.taskAcceptanceMaxRoundsFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle(
                L10n.Settings.AI.taskAcceptanceVisionEnabled,
                isOn: Binding(
                    get: { chat.taskAcceptanceVisionEnabled },
                    set: { chat.taskAcceptanceVisionEnabled = $0 }
                )
            )
            .disabled(!chat.taskAcceptanceEnabled)

            Toggle(
                L10n.Settings.AI.workflowAutoStartAfterPlan,
                isOn: Binding(
                    get: { chat.workflowAutoStartAfterPlan },
                    set: { chat.workflowAutoStartAfterPlan = $0 }
                )
            )

            Text(L10n.Settings.AI.taskAcceptanceTemplatesHeader)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            ForEach(AITaskAcceptanceKind.allCases) { kind in
                VStack(alignment: .leading, spacing: 2) {
                    Text(AITaskAcceptanceTemplates.kindTitle(kind))
                        .font(.system(size: 12, weight: .medium))
                    Text(AITaskAcceptanceTemplates.kindSummary(kind))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }

            Text(L10n.Settings.AI.taskAcceptanceChecksHeader)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 6)

            Text(AITaskAcceptanceChecks.registeredCheckIDs.joined(separator: " · "))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text(L10n.Settings.AI.taskAcceptanceSection)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Settings.AI.taskAcceptanceEnabledFooter)
                Text(L10n.Settings.AI.taskAcceptanceWorkflowFooter)
                Text(L10n.Settings.AI.workflowAutoStartAfterPlanFooter)
                Text(L10n.Settings.AI.taskAcceptanceVisionEnabledFooter)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Workflow rules library

    private var workflowRulesPrefsSection: some View {
        Section {
            Toggle(
                L10n.Settings.AI.workflowPreferRuleLibrary,
                isOn: Binding(
                    get: { chat.workflowPreferRuleLibrary },
                    set: { chat.workflowPreferRuleLibrary = $0 }
                )
            )
            Toggle(
                L10n.Settings.AI.workflowAutoSaveOnSuccess,
                isOn: Binding(
                    get: { chat.workflowAutoSaveOnSuccess },
                    set: { chat.workflowAutoSaveOnSuccess = $0 }
                )
            )
            Toggle(
                L10n.Settings.AI.workflowAutoStartAfterPlan,
                isOn: Binding(
                    get: { chat.workflowAutoStartAfterPlan },
                    set: { chat.workflowAutoStartAfterPlan = $0 }
                )
            )
            Picker(
                L10n.Settings.AI.workflowDefaultAdvanceMode,
                selection: Binding(
                    get: { chat.workflowDefaultAdvanceMode },
                    set: { chat.workflowDefaultAdvanceMode = $0 }
                )
            ) {
                Text(L10n.Settings.AI.workflowAdvanceAutomatic).tag(AIWorkflowAdvanceMode.automatic)
                Text(L10n.Settings.AI.workflowAdvanceManual).tag(AIWorkflowAdvanceMode.manual)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.Settings.AI.workflowRuleMatchThreshold)
                    Spacer()
                    Text(String(format: "%.2f", chat.workflowRuleMatchThreshold))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { chat.workflowRuleMatchThreshold },
                        set: { chat.workflowRuleMatchThreshold = $0 }
                    ),
                    in: 0.05...0.8,
                    step: 0.05
                )
            }
        } header: {
            Text(L10n.Settings.AI.workflowRulesPrefsHeader)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Settings.AI.workflowRulesPrefsFooter)
                Text(L10n.Settings.AI.workflowDefaultAdvanceModeFooter)
                Text(L10n.Settings.AI.workflowAutoStartAfterPlanFooter)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var workflowRulesListSection: some View {
        Section {
            if workflowRules.rules.isEmpty {
                Text(L10n.Settings.AI.workflowRulesEmpty)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(workflowRules.rules) { rule in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(rule.title)
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Text(sourceBadge(rule.source))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text("\(rule.taskFamily) · \(rule.definition.nodes.count) nodes · \(rule.stats.useCount)/\(rule.stats.successCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Toggle(
                                L10n.Settings.AI.workflowRuleEnabled,
                                isOn: Binding(
                                    get: { rule.status == .active },
                                    set: { workflowRules.setEnabled(id: rule.id, enabled: $0) }
                                )
                            )
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .help(L10n.Settings.AI.workflowRuleEnabled)

                            Button(L10n.Settings.AI.workflowRuleShowDetail) {
                                selectedWorkflowRuleID =
                                    selectedWorkflowRuleID == rule.id ? nil : rule.id
                            }
                            .controlSize(.mini)

                            if rule.source == .builtin {
                                Button(L10n.Settings.AI.workflowRuleDuplicate) {
                                    _ = workflowRules.duplicateAsUserRule(id: rule.id)
                                }
                                .controlSize(.mini)
                            } else {
                                Button(L10n.Settings.AI.workflowRuleDelete, role: .destructive) {
                                    workflowRules.delete(id: rule.id)
                                }
                                .controlSize(.mini)
                            }
                        }
                        if selectedWorkflowRuleID == rule.id {
                            Text(rule.goal)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(rule.definition.nodes) { node in
                                Text("• \(node.title) (\(node.kind.rawValue))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text(L10n.Settings.AI.workflowRulesListHeader)
        }
    }

    private var workflowRulesMatchTestSection: some View {
        Section {
            TextField(
                L10n.Settings.AI.workflowMatchProbePlaceholder,
                text: $workflowMatchProbe
            )
            .onSubmit { runWorkflowMatchProbe() }
            Button(L10n.Settings.AI.workflowMatchProbeAction) {
                runWorkflowMatchProbe()
            }
            .disabled(workflowMatchProbe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if workflowMatchPreview.isEmpty, !workflowMatchProbe.isEmpty {
                Text(L10n.Settings.AI.workflowMatchProbeEmpty)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(workflowMatchPreview) { match in
                HStack {
                    Text(match.rule.title)
                    Spacer()
                    Text(String(format: "%.2f", match.score))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.Settings.AI.workflowMatchProbeHeader)
        } footer: {
            Text(L10n.Settings.AI.workflowMatchProbeFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var workflowRulesSnapshotsSection: some View {
        Section {
            if workflowRules.successfulSnapshots.isEmpty {
                Text(L10n.Settings.AI.workflowSnapshotsEmpty)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(workflowRules.successfulSnapshots.prefix(12)) { snap in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snap.title)
                                .font(.system(size: 12, weight: .medium))
                            Text(snap.goal)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button(L10n.Settings.AI.workflowSnapshotImport) {
                            _ = workflowRules.importFromSnapshot(snap)
                        }
                        .controlSize(.mini)
                    }
                }
            }
        } header: {
            Text(L10n.Settings.AI.workflowSnapshotsHeader)
        } footer: {
            Text(L10n.Settings.AI.workflowSnapshotsFooter)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func runWorkflowMatchProbe() {
        let q = workflowMatchProbe.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            workflowMatchPreview = []
            return
        }
        workflowMatchPreview = workflowRules.match(
            goal: q,
            threshold: chat.workflowRuleMatchThreshold
        )
    }

    private func sourceBadge(_ source: AIWorkflowRuleSource) -> String {
        switch source {
        case .builtin: return L10n.AI.Workflow.sourceBuiltin
        case .learned: return L10n.AI.Workflow.sourceLearned
        case .user: return L10n.AI.Workflow.sourceUser
        }
    }

    private var webResearchSection: some View {
        Section {
            Picker(L10n.Settings.AI.WebResearch.gate, selection: $webResearch.gate) {
                ForEach(WebResearchGate.allCases) { gate in
                    Text(gate.title).tag(gate)
                }
            }

            Picker(L10n.Settings.AI.WebResearch.defaultMode, selection: $webResearch.defaultMode) {
                ForEach(WebResearchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Toggle(
                L10n.Settings.AI.WebResearch.yuanbaoEnabled,
                isOn: $webResearch.runtime.yuanbaoEnabled
            )
            if webResearch.runtime.yuanbaoEnabled {
                KeyEquivalentAPIKeyField(
                    text: $yuanbaoSecretIDDraft,
                    isVisible: false,
                    placeholder: L10n.Settings.AI.WebResearch.yuanbaoSecretID
                )
                .frame(height: 28)
                KeyEquivalentAPIKeyField(
                    text: $yuanbaoSecretKeyDraft,
                    isVisible: false,
                    placeholder: L10n.Settings.AI.WebResearch.yuanbaoSecretKey
                )
                .frame(height: 28)
                Toggle(
                    L10n.Settings.AI.WebResearch.yuanbaoOpenSummary,
                    isOn: $webResearch.runtime.yuanbaoOpenSummary
                )
                HStack {
                    Button(L10n.Settings.AI.WebResearch.yuanbaoSave) {
                        do {
                            try YuanbaoCredentialsStore.save(
                                secretID: yuanbaoSecretIDDraft,
                                secretKey: yuanbaoSecretKeyDraft
                            )
                            yuanbaoStatusMessage = L10n.Settings.AI.WebResearch.yuanbaoSaved
                            Task { await refreshDoctor() }
                        } catch {
                            yuanbaoStatusMessage = error.localizedDescription
                        }
                    }
                    Button(L10n.Settings.AI.WebResearch.yuanbaoTest) {
                        Task { await testYuanbao() }
                    }
                    .disabled(yuanbaoTestBusy)
                }
                if let yuanbaoStatusMessage {
                    Text(yuanbaoStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Toggle(
                L10n.Settings.AI.WebResearch.openWebSearchEnabled,
                isOn: $webResearch.runtime.openWebSearchEnabled
            )
            if webResearch.runtime.openWebSearchEnabled {
                TextField(
                    L10n.Settings.AI.WebResearch.openWebSearchEngines,
                    text: $webResearch.runtime.openWebSearchEngines
                )
                .textFieldStyle(.roundedBorder)
                .help("bing,baidu")
                Text(L10n.Settings.AI.WebResearch.openWebSearchHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker(L10n.Settings.AI.WebResearch.lightBackend, selection: $webResearch.runtime.lightBackend) {
                ForEach(WebSearchBackendKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }

            if webResearch.runtime.lightBackend == .tinysearchHTTP {
                TextField(
                    L10n.Settings.AI.WebResearch.lightBaseURL,
                    text: $webResearch.runtime.lightBaseURL
                )
            }

            if webResearch.runtime.lightBackend == .tinysearchMCP {
                TextField(
                    L10n.Settings.AI.WebResearch.lightExecutable,
                    text: $webResearch.runtime.lightExecutable
                )
                .help("uvx")
            }

            Picker(L10n.Settings.AI.WebResearch.deepBackend, selection: $webResearch.runtime.deepBackend) {
                ForEach(DeepResearchBackendKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }

            if webResearch.runtime.deepBackend == .agenticResearchHTTP {
                TextField(
                    L10n.Settings.AI.WebResearch.deepBaseURL,
                    text: $webResearch.runtime.deepBaseURL
                )
            }

            if webResearch.runtime.deepBackend == .agenticResearchMCP {
                TextField(
                    L10n.Settings.AI.WebResearch.deepExecutable,
                    text: $webResearch.runtime.deepExecutable
                )
                .help("python3")

                Text(L10n.Settings.AI.WebResearch.deepInstallHint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if webResearch.runtime.deepBackend != .none {
                Button(L10n.Settings.AI.WebResearch.resetMemory) {
                    Task {
                        resetMemoryMessage = await WebResearchBootstrap.deepAdapter?.resetMemory()
                            ?? L10n.AI.WebResearch.deepBackendMissing
                    }
                }
                if let resetMemoryMessage {
                    Text(resetMemoryMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Text(L10n.Settings.AI.WebResearch.coveFooter)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(
                L10n.Settings.AI.WebResearch.localQueryLog,
                isOn: $webResearch.runtime.localQueryLogEnabled
            )

            Toggle(
                L10n.Settings.AI.WebResearch.proxyEnabled,
                isOn: $webResearch.runtime.proxyEnabled
            )

            if webResearch.runtime.proxyEnabled {
                TextField(
                    L10n.Settings.AI.WebResearch.proxyHost,
                    text: $webResearch.runtime.proxyHost
                )
                .textFieldStyle(.roundedBorder)

                TextField(
                    L10n.Settings.AI.WebResearch.proxyPort,
                    text: Binding(
                        get: { String(webResearch.runtime.proxyPort) },
                        set: { raw in
                            let digits = raw.filter(\.isNumber)
                            if let value = Int(digits), (1...65_535).contains(value) {
                                webResearch.runtime.proxyPort = value
                            } else if digits.isEmpty {
                                webResearch.runtime.proxyPort = 7890
                            }
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)

                Toggle(
                    L10n.Settings.AI.WebResearch.previewProxyEnabled,
                    isOn: $webResearch.runtime.previewProxyEnabled
                )

                if let proxyURL = webResearch.runtime.resolvedProxyURLString() {
                    Text(L10n.Settings.AI.WebResearch.proxyPreview(proxyURL))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                Text(L10n.Settings.AI.WebResearch.previewProxyHelp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(doctorColor)
                    .frame(width: 10, height: 10)
                    .padding(.top, 4)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Settings.AI.WebResearch.doctorStatus)
                        .font(.caption.weight(.semibold))
                    Text(doctorSummaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !webResearch.doctorReport.detail.isEmpty {
                        Text(webResearch.doctorReport.detail)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(6)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack {
                Button(L10n.Settings.AI.WebResearch.refreshDoctor) {
                    Task { await refreshDoctor() }
                }
                .disabled(doctorBusy)

                Button(L10n.Settings.AI.WebResearch.resetRuntime) {
                    webResearch.resetRuntimeToDefaults()
                }
            }

            Text(L10n.Settings.AI.WebResearch.installHint)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        } header: {
            Text(L10n.Settings.AI.WebResearch.section)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Settings.AI.WebResearch.footer)
                Text(L10n.Settings.AI.WebResearch.cascadeFooter)
                Text(L10n.Settings.AI.WebResearch.localQueryLogFooter)
                Text(L10n.Settings.AI.WebResearch.proxyFooter)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func testYuanbao() async {
        yuanbaoTestBusy = true
        defer { yuanbaoTestBusy = false }
        do {
            try YuanbaoCredentialsStore.save(
                secretID: yuanbaoSecretIDDraft,
                secretKey: yuanbaoSecretKeyDraft
            )
        } catch {
            yuanbaoStatusMessage = error.localizedDescription
            return
        }
        let result = await YuanbaoSearchClient.connectivityTest(runtime: webResearch.runtime)
        switch result {
        case .success(let msg):
            yuanbaoStatusMessage = msg
        case .failure(let error):
            yuanbaoStatusMessage = error.localizedDescription
        }
        await refreshDoctor()
    }

    private var doctorColor: Color {
        switch webResearch.doctorReport.status {
        case .green: return .green
        case .yellow: return .yellow
        case .red: return .red
        case .unknown: return .secondary
        }
    }

    private var doctorSummaryText: String {
        let summary = webResearch.doctorReport.summary
        if summary.isEmpty {
            return "—"
        }
        return summary
    }

    private func refreshDoctor() async {
        doctorBusy = true
        defer { doctorBusy = false }
        await webResearch.refreshDoctor()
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

    private func moveProviders(fromOffsets source: IndexSet, toOffset destination: Int) {
        store.moveProviders(fromOffsets: source, toOffset: destination)
    }

    private func deleteProviders(at offsets: IndexSet) {
        let ids = offsets.map { store.providers[$0].id }
        for id in ids {
            store.removeProvider(id: id)
        }
        selectedProviderID = store.providers.first?.id
    }

    private func presentProviderEditor(_ mode: AIProviderEditorSheet.Mode) {
        let item: ProviderEditorSheetItem
        switch mode {
        case .add:
            item = ProviderEditorSheetItem(
                mode: .add,
                initialAPIKey: nil,
                initiallyDefault: store.providers.isEmpty
            )
        case .edit(let provider):
            item = ProviderEditorSheetItem(
                mode: .edit(provider),
                initialAPIKey: store.apiKey(for: provider.id),
                initiallyDefault: store.isDefaultProvider(provider.id)
            )
        }
        // 延后一拍再 present，避开 List 行按钮与 sheet 同帧冲突导致卡死。
        DispatchQueue.main.async {
            providerEditorItem = item
        }
    }

    private func presentAddModel(for providerID: UUID) {
        let target = ProviderSheetTarget(id: providerID)
        DispatchQueue.main.async {
            addModelProviderID = target
        }
    }

    private func presentFetchModels(for provider: AIProviderConfig) {
        let item = FetchModelsSheetItem(
            provider: provider,
            apiKey: provider.kind.requiresAPIKey ? store.apiKey(for: provider.id) : nil
        )
        DispatchQueue.main.async {
            fetchModelsItem = item
        }
    }
}

// MARK: - Sheet items

private struct ProviderEditorSheetItem: Identifiable {
    let id: UUID
    let mode: AIProviderEditorSheet.Mode
    let initialAPIKey: String?
    let initiallyDefault: Bool

    init(mode: AIProviderEditorSheet.Mode, initialAPIKey: String?, initiallyDefault: Bool) {
        self.mode = mode
        self.initialAPIKey = initialAPIKey
        self.initiallyDefault = initiallyDefault
        switch mode {
        case .add:
            self.id = UUID()
        case .edit(let provider):
            self.id = provider.id
        }
    }
}

private struct ProviderSheetTarget: Identifiable {
    let id: UUID
}

private struct FetchModelsSheetItem: Identifiable {
    var id: UUID { provider.id }
    let provider: AIProviderConfig
    let apiKey: String?
}
