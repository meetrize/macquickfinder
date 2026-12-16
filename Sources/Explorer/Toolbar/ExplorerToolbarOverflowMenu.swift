import SwiftUI

/// 顶栏「更多」箭头：承载从右向左溢出的工具栏项。
struct ExplorerToolbarOverflowMenu: View {
    let overflowEntries: [ToolbarVisibleEntry]
    let layout: ToolbarLayoutConfig
    let environment: ExplorerToolbarEnvironment

    var body: some View {
        Menu {
            ForEach(overflowEntries) { entry in
                overflowItem(entry)
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(
                    width: ExplorerToolbarMetrics.iconHitSize,
                    height: ExplorerToolbarMetrics.iconHitSize
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help(L10n.Toolbar.overflow)
        .accessibilityLabel(L10n.Toolbar.overflow)
    }

    @ViewBuilder
    private func overflowItem(_ entry: ToolbarVisibleEntry) -> some View {
        switch entry.kind {
        case .builtin:
            if let builtin = ToolbarBuiltinID(rawValue: entry.id) {
                builtinOverflowItem(builtin)
            }
        case .openApp:
            if let action = layout.customAction(for: entry.id) {
                Button(action.displayName) {
                    environment.performOpenApp(action)
                }
                .disabled(isOpenAppDisabled(action))
            }
        case .openShortcut:
            if let action = layout.customShortcut(for: entry.id) {
                Button(action.displayName) {
                    environment.performOpenShortcut(action)
                }
            }
        }
    }

    @ViewBuilder
    private func builtinOverflowItem(_ builtin: ToolbarBuiltinID) -> some View {
        switch builtin {
        case .sortMenu:
            Menu(L10n.Toolbar.sort) {
                ForEach(SortOrder.allCases) { order in
                    Button {
                        environment.setSortOrder(order)
                    } label: {
                        if environment.sortOrder == order {
                            Label(order.displayName, systemImage: "checkmark")
                        } else {
                            Text(order.displayName)
                        }
                    }
                }
            }
        case .browseSettingsMenu:
            Menu(L10n.Toolbar.browseSettings) {
                Button {
                    environment.layout.toggleRightPanelAutoHide()
                } label: {
                    toggleLabel(
                        L10n.Toolbar.autoHideRightPanel,
                        isOn: environment.layout.rightPanelMode == .auto
                    )
                }
                Button {
                    environment.toggleAutoCalculateDirectorySizes()
                } label: {
                    toggleLabel(
                        L10n.Toolbar.autoFolderSize,
                        isOn: environment.autoCalculateDirectorySizes
                    )
                }
                Button {
                    environment.toggleUseIconPreview()
                } label: {
                    toggleLabel(
                        L10n.Toolbar.useIconPreview,
                        isOn: environment.useIconPreview
                    )
                }
                Button {
                    environment.toggleHoverPreview()
                } label: {
                    toggleLabel(
                        L10n.Toolbar.hoverPreview,
                        isOn: environment.hoverPreviewEnabled
                    )
                }
            }
        case .thumbnailSizeSlider:
            EmptyView()
        default:
            Button(title(for: builtin)) {
                ToolbarBuiltinDispatcher.perform(builtin, environment: environment)
            }
            .disabled(isBuiltinDisabled(builtin))
        }
    }

    @ViewBuilder
    private func toggleLabel(_ title: String, isOn: Bool) -> some View {
        if isOn {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func title(for builtin: ToolbarBuiltinID) -> String {
        switch builtin {
        case .leftPanel:
            return environment.leftPanelMode == .hidden
                ? L10n.Toolbar.showLeftPanel
                : L10n.Toolbar.hideLeftPanel
        case .rightPanel:
            return environment.layout.isRightPanelVisible
                ? L10n.Toolbar.hideRightPanel
                : L10n.Toolbar.showRightPanel
        case .newWindow:
            return L10n.Toolbar.newWindow
        case .preview:
            return environment.activeChrome.showPreview ? L10n.Menu.hidePreview : L10n.Menu.showPreview
        case .snippets:
            return environment.activeChrome.showSnippets ? L10n.Menu.hideSnippets : L10n.Menu.showSnippets
        case .git:
            return environment.activeChrome.showGit ? L10n.Menu.hideGit : L10n.Menu.showGit
        case .recordOperations:
            return environment.isOperationRecording
                ? L10n.Toolbar.recordOperationsActive
                : L10n.Toolbar.recordOperations
        case .outputPanel:
            return environment.layout.isOutputPanelVisible
                ? L10n.Menu.hideOutputPanel
                : L10n.Menu.showOutputPanel
        case .newFolder:
            return L10n.Toolbar.newFolder
        case .newFile:
            return L10n.Toolbar.newFile
        case .delete:
            return L10n.Toolbar.delete
        case .toggleHiddenFiles:
            return environment.showHiddenFiles
                ? L10n.Toolbar.hideHiddenFiles
                : L10n.Toolbar.showHiddenFiles
        case .listView:
            return L10n.Toolbar.listView
        case .thumbnailView:
            return L10n.Toolbar.thumbnailView
        case .dualPane:
            return environment.layout.isDualPaneEnabled
                ? L10n.Toolbar.dualPaneOff
                : L10n.Toolbar.dualPaneOn
        case .sortMenu:
            return L10n.Toolbar.sort
        case .browseSettingsMenu:
            return L10n.Toolbar.browseSettings
        case .thumbnailSizeSlider:
            return L10n.Toolbar.thumbnailSize
        }
    }

    private func isBuiltinDisabled(_ builtin: ToolbarBuiltinID) -> Bool {
        if builtin == .delete {
            return environment.deletableSelectedItems.isEmpty
        }
        return false
    }

    private func isOpenAppDisabled(_ action: CustomOpenAppAction) -> Bool {
        switch action.selectionPolicy {
        case .requireSelection:
            return environment.selectedItems.isEmpty
        case .passSelectionIfAvailable, .passCurrentDirectory:
            return false
        }
    }
}
