import SwiftUI

struct ExplorerDynamicToolbar<SearchContent: View>: ToolbarContent {
    @ObservedObject var store: ToolbarCustomizationStore
    let environment: ExplorerToolbarEnvironment
    var windowWidth: CGFloat
    @Binding var searchAccessoryWidth: CGFloat
    @ViewBuilder let searchContent: () -> SearchContent

    private var activeLayout: ToolbarLayoutConfig {
        store.workingLayout
    }

    private var responsiveLayout: ToolbarResponsiveLayout.Result {
        ToolbarResponsiveLayout.compute(
            windowWidth: windowWidth,
            layout: activeLayout,
            searchAccessoryWidth: searchAccessoryWidth
        )
    }

    var body: some ToolbarContent {
        if activeLayout.items(in: .leading).isEmpty == false || store.isCustomizing {
            ToolbarItem(id: "toolbar.leading", placement: .navigation) {
                zoneStrip(.leading)
                    .fixedSize(horizontal: true, vertical: true)
            }
            .hideSharedBackgroundIfAvailable()
        }

        // Flexible Space：把后续项推到窗口最右侧。
        ToolbarItem(id: "toolbar.flexibleSpace") {
            Spacer(minLength: 0)
        }

        if activeLayout.items(in: .main).isEmpty == false
            || store.isCustomizing
            || responsiveLayout.showsOverflowButton {
            ToolbarItem(id: "toolbar.main", placement: .primaryAction) {
                zoneStrip(.main)
                    .fixedSize(horizontal: true, vertical: true)
            }
            .hideSharedBackgroundIfAvailable()
        }

        if activeLayout.items(in: .trailing).isEmpty == false || store.isCustomizing {
            ToolbarItem(id: "toolbar.trailing", placement: .primaryAction) {
                zoneStrip(.trailing)
                    .fixedSize(horizontal: true, vertical: true)
            }
            .hideSharedBackgroundIfAvailable()
        }

        // 末项常被 NSToolbar 拉宽：内容右对齐，贴窗口右缘。
        ToolbarItem(id: "toolbar.search", placement: .primaryAction) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                searchContent()
                    .opacity(store.isCustomizing ? 0.45 : 1)
                    .allowsHitTesting(!store.isCustomizing)
                    .onPreferenceChange(ToolbarSearchAccessoryWidthKey.self) { width in
                        guard width > 0, abs(width - searchAccessoryWidth) > 0.5 else { return }
                        searchAccessoryWidth = width
                    }
                    .environment(\.toolbarResponsiveSearchFieldWidth, responsiveLayout.searchFieldWidth)
                    .fixedSize(horizontal: true, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .hideSharedBackgroundIfAvailable()
    }

    @ViewBuilder
    private func zoneStrip(_ zone: ToolbarZone) -> some View {
        let entries = activeLayout.items(in: zone)

        if store.isCustomizing {
            ToolbarCustomizationZoneStrip(
                zone: zone,
                entries: entries,
                store: store
            ) { entry, _ in
                toolbarCell(entry: entry)
            }
        } else if zone == .main {
            mainZoneStrip(entries: entries)
        } else if zone == .leading {
            leadingZoneStrip(entries: entries)
        } else {
            HStack(spacing: ExplorerToolbarMetrics.iconSpacing) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { _, entry in
                    toolbarCell(entry: entry)
                }
            }
        }
    }

    @ViewBuilder
    private func leadingZoneStrip(entries: [ToolbarVisibleEntry]) -> some View {
        let fileActionIDs = Set([
            ToolbarBuiltinID.newFile.rawValue,
            ToolbarBuiltinID.newFolder.rawValue,
            ToolbarBuiltinID.delete.rawValue,
        ])
        let fileActions = ToolbarMainGroup.sortedEntries(
            entries.filter { fileActionIDs.contains($0.id) }
        )
        let rest = entries.filter { !fileActionIDs.contains($0.id) }

        HStack(spacing: ExplorerToolbarMetrics.iconSpacing) {
            ForEach(fileActions) { entry in
                toolbarCell(entry: entry)
            }
            if !fileActions.isEmpty, !rest.isEmpty {
                ToolbarGroupDivider()
            }
            ForEach(rest) { entry in
                toolbarCell(entry: entry)
            }
        }
    }

    @ViewBuilder
    private func mainZoneStrip(entries: [ToolbarVisibleEntry]) -> some View {
        let plan = store.isCustomizing
            ? ToolbarResponsiveLayout.Result(
                visibleMain: ToolbarMainGroup.groupedEntries(entries).flatMap { $0 },
                overflowMain: [],
                searchFieldWidth: ToolbarResponsiveLayout.maxSearchFieldWidth
            )
            : responsiveLayout

        let groups = ToolbarMainGroup.groupedEntries(plan.visibleMain)

        HStack(spacing: ExplorerToolbarMetrics.iconSpacing) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, groupEntries in
                if index > 0 {
                    ToolbarGroupDivider()
                }
                ForEach(groupEntries) { entry in
                    toolbarCell(entry: entry)
                }
            }

            if plan.showsOverflowButton {
                if !groups.isEmpty {
                    ToolbarGroupDivider()
                }
                ExplorerToolbarOverflowMenu(
                    overflowEntries: plan.overflowMain,
                    layout: activeLayout,
                    environment: environment.withCustomizing(store.isCustomizing)
                )
            }
        }
        .animation(.easeInOut(duration: 0.12), value: plan.visibleMain.map(\.id))
    }

    @ViewBuilder
    private func toolbarCell(entry: ToolbarVisibleEntry) -> some View {
        let resolvedEnvironment = environment.withCustomizing(store.isCustomizing)

        if store.isCustomizing {
            ToolbarDraggableChip(
                itemID: entry.id,
                kind: entry.kind,
                source: .toolbar
            ) {
                ToolbarItemChipLabel(
                    entry: entry,
                    layout: activeLayout,
                    environment: resolvedEnvironment
                )
            }
            .accessibilityIdentifier(ToolbarItemIdentity.accessibilityIdentifier(for: entry.id))
            .overlay {
                ToolbarItemFrameReporter(itemID: entry.id)
                    .frame(
                        width: ExplorerToolbarMetrics.iconHitSize,
                        height: ExplorerToolbarMetrics.iconHitSize
                    )
                    .allowsHitTesting(false)
            }
            .contextMenu {
                customizingContextMenu(for: entry)
            }
        } else {
            ExplorerToolbarItemView(
                entry: entry,
                layout: activeLayout,
                environment: resolvedEnvironment
            )
            .accessibilityIdentifier(ToolbarItemIdentity.accessibilityIdentifier(for: entry.id))
            .overlay {
                ToolbarItemFrameReporter(itemID: entry.id)
                    .frame(
                        width: ExplorerToolbarMetrics.iconHitSize,
                        height: ExplorerToolbarMetrics.iconHitSize
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func customizingContextMenu(for entry: ToolbarVisibleEntry) -> some View {
        switch entry.kind {
        case .openShortcut:
            if let shortcut = activeLayout.customShortcut(for: entry.id) {
                Button(L10n.Toolbar.changeIcon) {
                    store.changeCustomOpenShortcutIcon(id: shortcut.id)
                }
                if shortcut.customIconPath != nil {
                    Button(L10n.Toolbar.resetIcon) {
                        store.clearCustomOpenShortcutIcon(id: shortcut.id)
                    }
                }
                Button(L10n.Action.delete, role: .destructive) {
                    store.deleteCustomOpenShortcut(id: shortcut.id)
                }
            }
        case .openApp:
            if let action = activeLayout.customAction(for: entry.id) {
                Button(L10n.Toolbar.changeIcon) {
                    store.changeCustomOpenAppIcon(id: action.id)
                }
                if action.customIconPath != nil {
                    Button(L10n.Toolbar.resetIcon) {
                        store.clearCustomOpenAppIcon(id: action.id)
                    }
                }
                Button(L10n.Toolbar.openAppEdit) {
                    environment.editOpenApp(action)
                }
                Button(L10n.Action.delete, role: .destructive) {
                    store.deleteCustomOpenApp(id: action.id)
                }
            }
        case .builtin:
            EmptyView()
        }
    }
}

/// 由工具栏注入，供搜索框读取统一计算后的宽度。
private struct ToolbarResponsiveSearchFieldWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = ToolbarResponsiveLayout.maxSearchFieldWidth
}

extension EnvironmentValues {
    var toolbarResponsiveSearchFieldWidth: CGFloat {
        get { self[ToolbarResponsiveSearchFieldWidthKey.self] }
        set { self[ToolbarResponsiveSearchFieldWidthKey.self] = newValue }
    }
}

/// 搜索配件宽度回传给工具栏，参与溢出预算。
struct ToolbarSearchAccessoryWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
