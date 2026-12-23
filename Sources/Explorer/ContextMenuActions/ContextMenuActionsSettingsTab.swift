import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 设置 → 右键菜单：自定义项列表与编辑器。
struct ContextMenuActionsSettingsTab: View {
    @ObservedObject private var store = ContextMenuActionStore.shared
    @State private var selection: UUID?
    @State private var draft: ContextMenuActionItem?

    var body: some View {
        HSplitView {
            listPane
                .frame(minWidth: 240, idealWidth: 280)
            editorPane
                .frame(minWidth: 360)
        }
        .padding(12)
        .onAppear {
            store.ensureLoaded()
            if selection == nil {
                selection = store.items.first?.id
                draft = store.items.first
            }
        }
        .onChange(of: selection) { newID in
            if let newID, let item = store.item(id: newID) {
                draft = item
            } else {
                draft = nil
            }
        }
    }

    private var listPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Settings.ContextMenu.listHeader)
                .font(.headline)
            List(selection: $selection) {
                ForEach(store.items) { item in
                    HStack {
                        Image(systemName: item.enabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(item.enabled ? .green : .secondary)
                            .font(.caption)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title.isEmpty ? L10n.Settings.ContextMenu.untitled : item.title)
                                .lineLimit(1)
                            Text(kindLabel(item.actionKind))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(item.id)
                }
                .onMove(perform: store.move)
            }
            .listStyle(.sidebar)

            HStack {
                Button {
                    addItem()
                } label: {
                    Label(L10n.Settings.ContextMenu.add, systemImage: "plus")
                }
                Menu(L10n.Settings.ContextMenu.templates) {
                    Button(L10n.Settings.ContextMenu.templateVSCode) {
                        addTemplate(.vsCode)
                    }
                    Button(L10n.Settings.ContextMenu.templateEchoPath) {
                        addTemplate(.echoPath)
                    }
                    Button(L10n.Settings.ContextMenu.templateReveal) {
                        addTemplate(.reveal)
                    }
                    Button(L10n.Settings.ContextMenu.templateSeparator) {
                        addTemplate(.separator)
                    }
                }
                Spacer()
                Button(role: .destructive) {
                    deleteSelected()
                } label: {
                    Label(L10n.Settings.ContextMenu.delete, systemImage: "trash")
                }
                .disabled(selection == nil)
            }
            .labelStyle(.iconOnly)
        }
    }

    @ViewBuilder
    private var editorPane: some View {
        if let item = draft {
            Form {
                Section {
                    Toggle(L10n.Settings.ContextMenu.enabled, isOn: binding(\.enabled, on: item))
                    TextField(L10n.Settings.ContextMenu.title, text: binding(\.title, on: item))
                    TextField(
                        L10n.Settings.ContextMenu.iconSFSymbol,
                        text: Binding(
                            get: { item.iconSFSymbol ?? "" },
                            set: { newValue in
                                var next = item
                                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                next.iconSFSymbol = trimmed.isEmpty ? nil : trimmed
                                commit(next)
                            }
                        )
                    )
                } header: {
                    Text(L10n.Settings.ContextMenu.sectionBasics)
                }

                Section {
                    targetToggles(for: item)
                    Picker(L10n.Settings.ContextMenu.placement, selection: binding(\.placement, on: item)) {
                        ForEach(ContextMenuPlacement.allCases) { placement in
                            Text(placementLabel(placement)).tag(placement)
                        }
                    }
                    Picker(L10n.Settings.ContextMenu.selectionCount, selection: binding(\.selectionCount, on: item)) {
                        Text(L10n.Settings.ContextMenu.selectionOneOrMore).tag(ContextMenuSelectionCount.oneOrMore)
                        Text(L10n.Settings.ContextMenu.selectionExactlyOne).tag(ContextMenuSelectionCount.exactlyOne)
                        Text(L10n.Settings.ContextMenu.selectionTwoOrMore).tag(ContextMenuSelectionCount.twoOrMore)
                    }
                    TextField(
                        L10n.Settings.ContextMenu.extensions,
                        text: Binding(
                            get: { item.extensions.joined(separator: ", ") },
                            set: { raw in
                                var next = item
                                next.extensions = raw
                                    .split(separator: ",")
                                    .map {
                                        $0.trimmingCharacters(in: .whitespacesAndNewlines)
                                            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                                            .lowercased()
                                    }
                                    .filter { !$0.isEmpty }
                                commit(next)
                            }
                        )
                    )
                } header: {
                    Text(L10n.Settings.ContextMenu.sectionVisibility)
                } footer: {
                    Text(L10n.Settings.ContextMenu.extensionsFooter)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    Picker(L10n.Settings.ContextMenu.actionKind, selection: binding(\.actionKind, on: item)) {
                        ForEach(ContextMenuActionKind.allCases) { kind in
                            Text(kindLabel(kind)).tag(kind)
                        }
                    }
                    actionFields(for: item)
                    Picker(L10n.Settings.ContextMenu.confirm, selection: binding(\.confirm, on: item)) {
                        Text(L10n.Settings.ContextMenu.confirmNever).tag(ContextMenuConfirmPolicy.never)
                        Text(L10n.Settings.ContextMenu.confirmDestructive).tag(ContextMenuConfirmPolicy.destructiveOnly)
                        Text(L10n.Settings.ContextMenu.confirmAlways).tag(ContextMenuConfirmPolicy.always)
                    }
                } header: {
                    Text(L10n.Settings.ContextMenu.sectionAction)
                }
            }
            .formStyle(.grouped)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "contextualmenu.and.cursorarrow")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text(L10n.Settings.ContextMenu.emptyTitle)
                    .font(.headline)
                Text(L10n.Settings.ContextMenu.emptySubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        }
    }

    private func targetToggles(for item: ContextMenuActionItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Settings.ContextMenu.targets)
            ForEach(ContextMenuSurface.allCases) { surface in
                Toggle(surfaceLabel(surface), isOn: Binding(
                    get: { item.targets.contains(surface) },
                    set: { on in
                        var next = item
                        var targets = Set(next.targets)
                        if on { targets.insert(surface) } else { targets.remove(surface) }
                        if targets.isEmpty { targets = [.file] }
                        next.targets = ContextMenuSurface.allCases.filter { targets.contains($0) }
                        commit(next)
                    }
                ))
            }
        }
    }

    @ViewBuilder
    private func actionFields(for item: ContextMenuActionItem) -> some View {
        switch item.actionKind {
        case .separator:
            Text(L10n.Settings.ContextMenu.separatorHint)
                .foregroundStyle(.secondary)
        case .openWithApp:
            HStack {
                TextField(
                    L10n.Settings.ContextMenu.appPath,
                    text: Binding(
                        get: { item.applicationPath ?? "" },
                        set: { v in
                            var next = item
                            next.applicationPath = v
                            commit(next)
                        }
                    )
                )
                Button(L10n.Settings.ContextMenu.chooseApp) {
                    chooseApp(for: item)
                }
            }
            Picker(L10n.Settings.ContextMenu.openAppMode, selection: binding(\.openAppMode, on: item)) {
                Text(L10n.Settings.ContextMenu.openAppOpenSelection).tag(ContextMenuOpenAppMode.openSelection)
                Text(L10n.Settings.ContextMenu.openAppLaunchOnly).tag(ContextMenuOpenAppMode.launchOnly)
                Text(L10n.Settings.ContextMenu.openAppOpenCwd).tag(ContextMenuOpenAppMode.openCwd)
            }
        case .runShell:
            TextField(
                L10n.Settings.ContextMenu.shellCommand,
                text: Binding(
                    get: { item.shellCommand ?? "" },
                    set: { v in
                        var next = item
                        next.shellCommand = v
                        commit(next)
                    }
                ),
                axis: .vertical
            )
            .lineLimit(3...8)
            Picker(
                L10n.Settings.ContextMenu.shellWorkingDirectory,
                selection: binding(\.shellWorkingDirectory, on: item)
            ) {
                Text(L10n.Settings.ContextMenu.shellCwd).tag(ContextMenuShellWorkingDirectory.currentDirectory)
                Text(L10n.Settings.ContextMenu.shellSelectionParent).tag(ContextMenuShellWorkingDirectory.firstSelectionParent)
                Text(L10n.Settings.ContextMenu.shellFixed).tag(ContextMenuShellWorkingDirectory.fixedPath)
            }
            if item.shellWorkingDirectory == .fixedPath {
                TextField(
                    L10n.Settings.ContextMenu.shellFixedPath,
                    text: Binding(
                        get: { item.shellFixedWorkingDirectory ?? "" },
                        set: { v in
                            var next = item
                            next.shellFixedWorkingDirectory = v
                            commit(next)
                        }
                    )
                )
            }
            Text(L10n.Settings.ContextMenu.shellVariablesHint)
                .font(.caption)
                .foregroundStyle(.secondary)
        case .runSnippet:
            Picker(
                L10n.Settings.ContextMenu.snippet,
                selection: Binding(
                    get: { item.snippetID },
                    set: { id in
                        var next = item
                        next.snippetID = id
                        commit(next)
                    }
                )
            ) {
                Text(L10n.Settings.ContextMenu.snippetNone).tag(Optional<UUID>.none)
                ForEach(snippetOptions, id: \.id) { snippet in
                    Text(snippet.name).tag(Optional(snippet.id))
                }
            }
        case .revealInFinder:
            Text(L10n.Settings.ContextMenu.revealHint)
                .foregroundStyle(.secondary)
        case .copyToPath, .moveToPath:
            Toggle(
                L10n.Settings.ContextMenu.pickDestination,
                isOn: binding(\.pickDestinationEachTime, on: item)
            )
            if !item.pickDestinationEachTime {
                TextField(
                    L10n.Settings.ContextMenu.destinationPath,
                    text: Binding(
                        get: { item.destinationPath ?? "" },
                        set: { v in
                            var next = item
                            next.destinationPath = v
                            commit(next)
                        }
                    )
                )
            }
        }
    }

    private var snippetOptions: [Snippet] {
        SnippetStore.shared.ensureLoaded()
        return SnippetStore.shared.snippets.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func binding<T>(
        _ keyPath: WritableKeyPath<ContextMenuActionItem, T>,
        on item: ContextMenuActionItem
    ) -> Binding<T> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? item[keyPath: keyPath] },
            set: { newValue in
                var next = draft ?? item
                next[keyPath: keyPath] = newValue
                commit(next)
            }
        )
    }

    private func commit(_ item: ContextMenuActionItem) {
        draft = item
        store.update(item)
        selection = item.id
    }

    private func addItem() {
        let item = ContextMenuActionItem(
            title: L10n.Settings.ContextMenu.newItemTitle,
            actionKind: .runShell,
            shellCommand: "echo %p"
        )
        let created = store.add(item)
        selection = created.id
        draft = created
    }

    private enum TemplateKind {
        case vsCode, echoPath, reveal, separator
    }

    private func addTemplate(_ kind: TemplateKind) {
        let item: ContextMenuActionItem
        switch kind {
        case .vsCode:
            item = ContextMenuActionItem(
                title: L10n.Settings.ContextMenu.templateVSCode,
                iconSFSymbol: "chevron.left.forwardslash.chevron.right",
                targets: [.file, .folder],
                actionKind: .openWithApp,
                applicationPath: "/Applications/Visual Studio Code.app",
                openAppMode: .openSelection
            )
        case .echoPath:
            item = ContextMenuActionItem(
                title: L10n.Settings.ContextMenu.templateEchoPath,
                iconSFSymbol: "terminal",
                targets: [.file, .folder],
                actionKind: .runShell,
                shellCommand: "echo %p"
            )
        case .reveal:
            item = ContextMenuActionItem(
                title: L10n.Settings.ContextMenu.templateReveal,
                iconSFSymbol: "finder",
                targets: [.file, .folder, .blank],
                selectionCount: .oneOrMore,
                actionKind: .revealInFinder
            )
        case .separator:
            item = ContextMenuActionItem(
                title: "—",
                targets: [.file, .folder, .blank],
                actionKind: .separator
            )
        }
        let created = store.add(item)
        selection = created.id
        draft = created
    }

    private func deleteSelected() {
        guard let id = selection else { return }
        store.delete(id: id)
        selection = store.items.first?.id
        draft = store.items.first
    }

    private func chooseApp(for item: ContextMenuActionItem) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L10n.Settings.ContextMenu.chooseApp
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var next = item
        next.applicationPath = url.path
        next.bundleIdentifier = Bundle(url: url)?.bundleIdentifier
        if next.title.isEmpty || next.title == L10n.Settings.ContextMenu.newItemTitle {
            next.title = url.deletingPathExtension().lastPathComponent
        }
        commit(next)
    }

    private func kindLabel(_ kind: ContextMenuActionKind) -> String {
        switch kind {
        case .separator: return L10n.Settings.ContextMenu.kindSeparator
        case .openWithApp: return L10n.Settings.ContextMenu.kindOpenWithApp
        case .runShell: return L10n.Settings.ContextMenu.kindRunShell
        case .runSnippet: return L10n.Settings.ContextMenu.kindRunSnippet
        case .revealInFinder: return L10n.Settings.ContextMenu.kindReveal
        case .copyToPath: return L10n.Settings.ContextMenu.kindCopyToPath
        case .moveToPath: return L10n.Settings.ContextMenu.kindMoveToPath
        }
    }

    private func surfaceLabel(_ surface: ContextMenuSurface) -> String {
        switch surface {
        case .file: return L10n.Settings.ContextMenu.targetFile
        case .folder: return L10n.Settings.ContextMenu.targetFolder
        case .blank: return L10n.Settings.ContextMenu.targetBlank
        }
    }

    private func placementLabel(_ placement: ContextMenuPlacement) -> String {
        switch placement {
        case .top: return L10n.Settings.ContextMenu.placementTop
        case .afterBuiltinOpen: return L10n.Settings.ContextMenu.placementAfterOpen
        case .beforeSnippets: return L10n.Settings.ContextMenu.placementBeforeSnippets
        case .beforeServices: return L10n.Settings.ContextMenu.placementBeforeServices
        case .bottom: return L10n.Settings.ContextMenu.placementBottom
        }
    }
}
