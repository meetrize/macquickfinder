import AppKit
import SwiftUI

// MARK: - Add / Edit Provider

struct AIProviderEditorSheet: View {
    enum Mode {
        case add
        case edit(AIProviderConfig)
    }

    let mode: Mode
    let onSave: (_ kind: AIProviderKind, _ displayName: String, _ baseURL: String, _ apiKey: String?, _ setAsDefault: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind: AIProviderKind
    @State private var displayName: String
    @State private var baseURL: String
    @State private var apiKey: String
    @State private var isAPIKeyVisible = false
    @State private var setAsDefault: Bool
    @State private var didCustomizeName = false
    @State private var didCustomizeURL = false
    @State private var isTesting = false
    @State private var testMessage: String?
    @State private var testSucceeded: Bool?

    init(
        mode: Mode,
        initialAPIKey: String? = nil,
        initiallyDefault: Bool = false,
        onSave: @escaping (_ kind: AIProviderKind, _ displayName: String, _ baseURL: String, _ apiKey: String?, _ setAsDefault: Bool) -> Void
    ) {
        self.mode = mode
        self.onSave = onSave
        switch mode {
        case .add:
            _kind = State(initialValue: .openAICompatible)
            _displayName = State(initialValue: AIProviderKind.openAICompatible.defaultDisplayName)
            _baseURL = State(initialValue: AIProviderKind.openAICompatible.defaultBaseURL)
            _apiKey = State(initialValue: "")
            _setAsDefault = State(initialValue: initiallyDefault)
        case .edit(let provider):
            _kind = State(initialValue: provider.kind)
            _displayName = State(initialValue: provider.displayName)
            _baseURL = State(initialValue: provider.baseURL)
            _apiKey = State(initialValue: initialAPIKey ?? "")
            _setAsDefault = State(initialValue: initiallyDefault)
            _didCustomizeName = State(initialValue: true)
            _didCustomizeURL = State(initialValue: true)
        }
    }

    private var title: String {
        switch mode {
        case .add: return L10n.Settings.AI.addProviderSheetTitle
        case .edit: return L10n.Settings.AI.editProviderSheetTitle
        }
    }

    private var canSave: Bool {
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isEditingKind: Bool {
        if case .edit = mode { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

            Divider()

            Form {
                Picker(L10n.Settings.AI.protocolKind, selection: $kind) {
                    ForEach(AIProviderKind.allCases) { item in
                        Text(item.defaultDisplayName).tag(item)
                    }
                }
                .disabled(!isEditingKind)
                .onChange(of: kind) { newKind in
                    guard isEditingKind else { return }
                    if !didCustomizeName {
                        displayName = newKind.defaultDisplayName
                    }
                    if !didCustomizeURL {
                        baseURL = newKind.defaultBaseURL
                    }
                }

                TextField(L10n.Settings.AI.displayName, text: $displayName)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: displayName) { _ in
                        didCustomizeName = true
                    }

                TextField(L10n.Settings.AI.baseURL, text: $baseURL)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: baseURL) { _ in
                        didCustomizeURL = true
                    }

                if kind.requiresAPIKey {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Settings.AI.apiKey)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            KeyEquivalentAPIKeyField(
                                text: $apiKey,
                                isVisible: isAPIKeyVisible,
                                placeholder: L10n.Settings.AI.apiKey,
                                onSubmit: nil
                            )
                            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
                            .layoutPriority(1)

                            Button {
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
                    }
                } else {
                    Text(L10n.Settings.AI.noAPIKeyNeeded)
                        .foregroundStyle(.secondary)
                }

                Toggle(L10n.Settings.AI.setAsDefault, isOn: $setAsDefault)
                    .toggleStyle(.switch)

                HStack(alignment: .center, spacing: 10) {
                    Button {
                        Task { await runConnectionTest() }
                    } label: {
                        if isTesting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text(L10n.Settings.AI.testConnection)
                        }
                    }
                    .disabled(isTesting || !canSave)

                    if let testMessage {
                        Text(testMessage)
                            .font(.caption)
                            .foregroundStyle(testSucceeded == true ? Color.green : Color.red)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            HStack {
                Spacer()
                Button(L10n.Action.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.Action.save) { commit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(minWidth: 420, idealWidth: 520, maxWidth: .infinity, minHeight: 380, idealHeight: 460, maxHeight: .infinity)
        .background(FieldEditorTextEditingKeyMonitor())
        .background(
            ResizableSheetWindowConfigurator(
                minSize: NSSize(width: 420, height: 380)
            )
        )
    }

    private func commit() {
        let key = kind.requiresAPIKey ? apiKey : nil
        onSave(
            kind,
            displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            key,
            setAsDefault
        )
        dismiss()
    }

    @MainActor
    private func runConnectionTest() async {
        isTesting = true
        testMessage = nil
        testSucceeded = nil
        defer { isTesting = false }

        let draftProvider = AIProviderConfig(
            id: {
                if case .edit(let provider) = mode { return provider.id }
                return UUID()
            }(),
            kind: kind,
            displayName: displayName,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            models: {
                if case .edit(let provider) = mode { return provider.models }
                return []
            }(),
            enabled: true
        )
        let key = kind.requiresAPIKey
            ? apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            : nil
        let result = await AIConnectionTester.test(
            provider: draftProvider,
            apiKey: (key?.isEmpty == false) ? key : nil
        )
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

/// 让 SwiftUI `.sheet` 宿主窗口可拖边调整宽高。
private struct ResizableSheetWindowConfigurator: NSViewRepresentable {
    var minSize: NSSize

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            Self.apply(to: view.window, minSize: minSize)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            Self.apply(to: nsView.window, minSize: minSize)
        }
    }

    private static func apply(to window: NSWindow?, minSize: NSSize) {
        guard let window else { return }
        if !window.styleMask.contains(.resizable) {
            window.styleMask.insert(.resizable)
        }
        window.minSize = minSize
    }
}

// MARK: - Add Model

struct AIAddModelSheet: View {
    let onSave: (_ modelID: String, _ displayName: String, _ setAsDefault: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var modelID = ""
    @State private var displayName = ""
    @State private var setAsDefault = false

    private var canSave: Bool {
        !modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Settings.AI.addModelSheetTitle)
                .font(.headline)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

            Divider()

            Form {
                TextField(L10n.Settings.AI.customModelID, text: $modelID)
                    .textFieldStyle(.roundedBorder)
                TextField(L10n.Settings.AI.customModelName, text: $displayName)
                    .textFieldStyle(.roundedBorder)
                Toggle(L10n.Settings.AI.setAsDefault, isOn: $setAsDefault)
                    .toggleStyle(.switch)
            }
            .formStyle(.grouped)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            Divider()

            HStack {
                Spacer()
                Button(L10n.Action.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.Action.save) { commit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 420)
        .background(FieldEditorTextEditingKeyMonitor())
    }

    private func commit() {
        let id = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(id, name.isEmpty ? id : name, setAsDefault)
        dismiss()
    }
}

// MARK: - Fetch Models

struct AIFetchModelsSheet: View {
    let provider: AIProviderConfig
    let apiKey: String?
    let onAdd: (_ models: [AIModelConfig]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var discovered: [RemoteAIModel] = []
    @State private var selectedIDs: Set<String> = []
    @State private var isFetching = false
    @State private var message: String?
    @State private var succeeded: Bool?

    private var addedIDs: Set<String> {
        Set(provider.models.map(\.modelID))
    }

    private var available: [RemoteAIModel] {
        discovered.filter { !addedIDs.contains($0.modelID) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.Settings.AI.fetchModelsSheetTitle)
                    .font(.headline)
                Spacer()
                Button {
                    Task { await fetch() }
                } label: {
                    if isFetching {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(L10n.Settings.AI.fetchModels, systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(isFetching)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(succeeded == true ? Color.secondary : Color.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                }

                if available.isEmpty {
                    Text(
                        discovered.isEmpty
                            ? L10n.Settings.AI.fetchModelsEmpty
                            : L10n.Settings.AI.discoveredAllAdded(discovered.count)
                    )
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding()
                } else {
                    List {
                        ForEach(available) { remote in
                            Toggle(isOn: Binding(
                                get: { selectedIDs.contains(remote.modelID) },
                                set: { isOn in
                                    if isOn {
                                        selectedIDs.insert(remote.modelID)
                                    } else {
                                        selectedIDs.remove(remote.modelID)
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(remote.displayName)
                                    Text(remote.modelID)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: false))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                    HStack {
                        Button(L10n.Settings.AI.selectAllDiscovered) {
                            selectedIDs = Set(available.map(\.modelID))
                        }
                        .disabled(available.allSatisfy { selectedIDs.contains($0.modelID) })

                        Button(L10n.Settings.AI.clearDiscoveredSelection) {
                            selectedIDs.removeAll()
                        }
                        .disabled(selectedIDs.isEmpty)

                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                Spacer()
                Button(L10n.Action.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.Settings.AI.addSelectedModels) {
                    let models = available
                        .filter { selectedIDs.contains($0.modelID) }
                        .map {
                            AIModelConfig(
                                modelID: $0.modelID,
                                displayName: $0.displayName,
                                capabilities: [.text]
                            )
                        }
                    onAdd(models)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedIDs.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 520, height: 480)
        .task {
            await fetch()
        }
    }

    @MainActor
    private func fetch() async {
        isFetching = true
        message = nil
        succeeded = nil
        defer { isFetching = false }

        let result = await AIModelCatalogFetcher.fetch(
            provider: provider,
            apiKey: provider.kind.requiresAPIKey ? apiKey : nil
        )
        switch result {
        case .success(let models):
            discovered = models
            let availableIDs = Set(models.map(\.modelID).filter { !addedIDs.contains($0) })
            selectedIDs = selectedIDs.intersection(availableIDs)
            succeeded = true
            if models.isEmpty {
                message = L10n.Settings.AI.fetchModelsEmpty
            } else if availableIDs.isEmpty {
                message = L10n.Settings.AI.discoveredAllAdded(models.count)
            } else {
                message = L10n.Settings.AI.fetchModelsSuccess(models.count, availableIDs.count)
            }
        case .failure(let error):
            discovered = []
            selectedIDs = []
            succeeded = false
            message = error.localizedDescription
        }
    }
}
