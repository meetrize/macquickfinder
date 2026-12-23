import SwiftUI
import FileList

struct SettingsView: View {
    @Environment(\.interfaceLanguageRevision) private var languageRevision
    @State private var selectedTab: SettingsTab = .general
    @State private var previewPrefillExtension: String?
    @State private var showPreviewRuleEditor = false

    var body: some View {
        let _ = languageRevision
        TabView(selection: $selectedTab) {
            GeneralSettingsTab()
                .tabItem {
                    Label(L10n.Settings.Tab.general, systemImage: "gearshape")
                }
                .tag(SettingsTab.general)

            SnippetsSettingsTab()
                .tabItem {
                    Label(L10n.Settings.Tab.snippets, systemImage: "terminal")
                }
                .tag(SettingsTab.snippets)

            ContextMenuActionsSettingsTab()
                .tabItem {
                    Label(L10n.Settings.Tab.contextMenu, systemImage: "contextualmenu.and.cursorarrow")
                }
                .tag(SettingsTab.contextMenu)

            PreviewSettingsTab(
                prefillExtension: $previewPrefillExtension,
                showEditor: $showPreviewRuleEditor
            )
            .tabItem {
                Label(L10n.Settings.Tab.preview, systemImage: "eye")
            }
            .tag(SettingsTab.preview)

            ShortcutsSettingsTab()
                .tabItem {
                    Label(L10n.Settings.Tab.shortcuts, systemImage: "keyboard")
                }
                .tag(SettingsTab.shortcuts)

            AISettingsTab()
                .tabItem {
                    Label(L10n.Settings.Tab.ai, systemImage: "sparkles")
                }
                .tag(SettingsTab.ai)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if let tab = SettingsWindowPresenter.shared.consumePendingSelectedTab() {
                selectedTab = tab
            }
            if let ext = SettingsWindowPresenter.shared.consumePendingPrefillExtension() {
                selectedTab = .preview
                previewPrefillExtension = ext
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openPreviewSettingsRequested)) { notification in
            selectedTab = .preview
            if let ext = notification.userInfo?["extension"] as? String {
                previewPrefillExtension = ext
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openGitSettingsRequested)) { _ in
            selectedTab = .general
        }
        .onReceive(NotificationCenter.default.publisher(for: .openGeneralSettingsRequested)) { _ in
            selectedTab = .general
        }
        .onReceive(NotificationCenter.default.publisher(for: .openAISettingsRequested)) { _ in
            selectedTab = .ai
        }
    }
}

private struct SnippetsSettingsTab: View {
    @ObservedObject private var settings = SnippetsSettings.shared
    @AppStorage(AppPreferences.OperationRecording.generalizePaths)
    private var generalizePathsByDefault = true
    @AppStorage(AppPreferences.OperationRecording.showBanner)
    private var showRecordingBanner = true

    var body: some View {
        ScrollView {
            Form {
                Section {
                    Picker(L10n.Settings.Snippets.outputColorScheme, selection: $settings.outputColorScheme) {
                        ForEach(OutputPanelColorScheme.allCases) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(L10n.Settings.Snippets.outputAppearanceSection)
                } footer: {
                    Text(L10n.Settings.Snippets.outputAppearanceFooter)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    Picker(L10n.Settings.Snippets.displayMode, selection: $settings.displayMode) {
                        ForEach(SnippetsDisplayMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Toggle(L10n.Settings.Snippets.pinRecent, isOn: $settings.pinRecentlyExecutedSnippets)
                    Stepper(value: $settings.maxConcurrentJobs, in: 1...4) {
                        Text(L10n.Settings.Snippets.jobConcurrencyLimit(settings.maxConcurrentJobs))
                    }
                    Toggle(L10n.Settings.Snippets.autoShowOutput, isOn: $settings.autoShowOutputPanelOnShellRun)
                    Toggle(L10n.Settings.Snippets.confirmDestructive, isOn: $settings.confirmDestructiveSnippets)
                }

                Section {
                    Toggle(L10n.Settings.Snippets.recordingGeneralizePaths, isOn: $generalizePathsByDefault)
                    Toggle(L10n.Settings.Snippets.recordingShowBanner, isOn: $showRecordingBanner)
                } header: {
                    Text(L10n.Settings.Snippets.recordingSection)
                } footer: {
                    Text(L10n.Settings.Snippets.recordingSectionFooter)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }
}

private struct GeneralSettingsTab: View {
    @ObservedObject private var languageSettings = InterfaceLanguageSettings.shared
    @ObservedObject private var activeLayout = ActiveWindowLayoutCenter.shared
    @StateObject private var dockLayoutFallback = DockLayoutSettingsModel()
    @AppStorage(AppPreferences.General.blankDoubleClickAction)
    private var blankDoubleClickAction = BlankDoubleClickAction.navigateToParent.rawValue
    @AppStorage(AppPreferences.General.windowSnapEnabled)
    private var windowSnapEnabled = true
    @AppStorage(AppPreferences.FileList.rowHoverHighlight)
    private var rowHoverHighlight = true
    @AppStorage(AppPreferences.General.singleWindowMode)
    private var singleWindowMode = false
    @AppStorage(AppPreferences.Layout.rightPanelMode)
    private var rightPanelModeRaw = RightPanelMode.auto.rawValue
    @AppStorage(AppPreferences.Directory.autoCalculateDirectorySizes)
    private var autoCalculateDirectorySizes = false
    @AppStorage(AppPreferences.Directory.useIconPreview)
    private var useIconPreview = false
    @AppStorage(AppPreferences.Preview.hoverPreviewEnabled)
    private var hoverPreviewEnabled = false
    @StateObject private var defaultFileViewerSettings = DefaultFileViewerSettingsModel()
    @StateObject private var gitSettings = GitSettingsModel()

    private var trailingHostModeBinding: Binding<PanelHostMode> {
        Binding(
            get: {
                activeLayout.keyWindowLayout?.primaryChrome.trailingHostMode
                    ?? dockLayoutFallback.hostMode
            },
            set: { mode in
                if let chrome = activeLayout.keyWindowLayout?.primaryChrome {
                    chrome.setTrailingHostMode(mode)
                } else {
                    dockLayoutFallback.hostMode = mode
                }
            }
        )
    }

    private var maxBottomColumnsBinding: Binding<Int> {
        Binding(
            get: {
                activeLayout.keyWindowLayout?.dockStore.maxBottomColumns
                    ?? dockLayoutFallback.maxBottomColumns
            },
            set: { value in
                if let layout = activeLayout.keyWindowLayout {
                    layout.dockStore.setMaxBottomColumns(value)
                } else {
                    dockLayoutFallback.maxBottomColumns = value
                }
            }
        )
    }

    var body: some View {
        ScrollView {
            Form {
                Section {
                    Picker(L10n.Settings.General.interfaceLanguage, selection: $languageSettings.language) {
                        ForEach(InterfaceLanguage.allCases) { language in
                            Text(language.pickerLabel).tag(language)
                        }
                    }
                    Text(L10n.Settings.General.interfaceLanguageFooter)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    Picker(L10n.Settings.General.blankDoubleClick, selection: $blankDoubleClickAction) {
                        ForEach(BlankDoubleClickAction.allCases) { action in
                            Text(action.displayName).tag(action.rawValue)
                        }
                    }
                    .pickerStyle(.radioGroup)
                }

                Section {
                    Toggle(L10n.Settings.General.windowSnap, isOn: $windowSnapEnabled)
                    Toggle(L10n.Settings.General.fileListRowHover, isOn: $rowHoverHighlight)
                }

                Section {
                    Toggle(L10n.Settings.General.singleWindowMode, isOn: $singleWindowMode)
                } footer: {
                    Text(L10n.Settings.General.singleWindowModeFooter)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    Toggle(L10n.Settings.General.autoFolderSize, isOn: $autoCalculateDirectorySizes)
                    Toggle(L10n.Settings.General.useIconPreview, isOn: $useIconPreview)
                    Toggle(L10n.Settings.General.hoverPreview, isOn: $hoverPreviewEnabled)
                } header: {
                    Text(L10n.Settings.General.browseSection)
                } footer: {
                    Text(L10n.Settings.General.browseSectionFooter)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    Picker(L10n.Settings.General.rightPanelMode, selection: $rightPanelModeRaw) {
                        Text(L10n.Settings.General.rightPanelAuto).tag(RightPanelMode.auto.rawValue)
                        Text(L10n.Settings.General.rightPanelPinned).tag(RightPanelMode.pinned.rawValue)
                    }
                    .pickerStyle(.radioGroup)
                    .onChange(of: rightPanelModeRaw) { _ in
                        // @AppStorage 已写入 UserDefaults；广播让已打开窗口立刻重算显隐。
                        NotificationCenter.default.post(name: .rightPanelModeDidChange, object: nil)
                    }

                    Picker(L10n.Settings.General.rightPanelLayout, selection: trailingHostModeBinding) {
                        Text(L10n.Settings.General.rightPanelLayoutStack).tag(PanelHostMode.stack)
                        Text(L10n.Settings.General.rightPanelLayoutTabs).tag(PanelHostMode.tabs)
                    }
                    .pickerStyle(.segmented)

                    Picker(L10n.Settings.General.maxBottomColumns, selection: maxBottomColumnsBinding) {
                        Text("2").tag(2)
                        Text("3").tag(3)
                        Text("4").tag(4)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(
                        L10n.Settings.General.rightPanelModeFooter
                            + "\n" + L10n.Settings.General.rightPanelLayoutFooter
                            + "\n" + L10n.Settings.General.maxBottomColumnsFooter
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }

                GitSettingsSection(model: gitSettings)
                DefaultFileViewerSettingsSection(model: defaultFileViewerSettings)
            }
            .formStyle(.grouped)
            .padding()
        }
        .onAppear {
            defaultFileViewerSettings.refresh()
            gitSettings.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openGitSettingsRequested)) { _ in
            gitSettings.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitSettingsDidChange)) { _ in
            gitSettings.refresh()
        }
    }
}

private struct GitSettingsSection: View {
    @ObservedObject var model: GitSettingsModel

    var body: some View {
        Section {
            LabeledContent(L10n.Settings.Git.executable) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.isAvailable ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                    Text(model.resolvedPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if let versionString = model.versionString {
                LabeledContent(L10n.Settings.Git.version) {
                    Text(versionString)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Button(L10n.Settings.Git.choose) {
                    model.chooseExecutable()
                }

                Button(L10n.Settings.Git.reset) {
                    model.resetToAutoDetect()
                }
                .disabled(!model.hasCustomPath)
            }

            if !model.isAvailable {
                Text(L10n.Settings.Git.notFound)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.Settings.Git.title)
        } footer: {
            Text(L10n.Settings.Git.footer)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert(L10n.Settings.Git.title, isPresented: alertBinding) {
            Button(L10n.Action.ok, role: .cancel) {
                model.alertMessage = nil
            }
        } message: {
            if let alertMessage = model.alertMessage {
                Text(alertMessage)
            }
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { model.alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    model.alertMessage = nil
                }
            }
        )
    }
}

private struct DefaultFileViewerSettingsSection: View {
    @ObservedObject var model: DefaultFileViewerSettingsModel

    var body: some View {
        Section {
            LabeledContent(L10n.Settings.DefaultViewer.current) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.isDefault ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                    Text(model.currentHandlerName)
                }
            }

            HStack {
                Button(L10n.Settings.DefaultViewer.set) {
                    model.setAsDefault()
                }
                .disabled(model.isDefault || model.isApplying)

                Button(L10n.Settings.DefaultViewer.restoreFinder) {
                    model.restoreFinder()
                }
                .disabled(model.isFinderDefault || model.isApplying)
            }

            if model.showsRestartReminder {
                Text(L10n.Settings.DefaultViewer.restartHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        } header: {
            Text(L10n.Settings.DefaultViewer.title)
        }
        .alert(L10n.Settings.DefaultViewer.title, isPresented: alertBinding) {
            Button(L10n.Action.ok, role: .cancel) {
                model.alertMessage = nil
            }
        } message: {
            if let alertMessage = model.alertMessage {
                Text(alertMessage)
            }
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { model.alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    model.alertMessage = nil
                }
            }
        )
    }
}

/// 无前台窗口时，设置页仍可改 dock 布局字段（写 dock.layout.v1）。
@MainActor
private final class DockLayoutSettingsModel: ObservableObject {
    private let store = WindowDockLayoutStore(defaults: .standard)

    var hostMode: PanelHostMode {
        get { store.trailingHostMode }
        set {
            store.setTrailingHostMode(newValue)
            objectWillChange.send()
        }
    }

    var maxBottomColumns: Int {
        get { store.maxBottomColumns }
        set {
            store.setMaxBottomColumns(newValue)
            objectWillChange.send()
        }
    }
}
