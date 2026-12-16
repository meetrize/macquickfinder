import Foundation

/// 从散落 UserDefaults 键构建 `WindowDockLayout`（一次性迁移）。
enum DockLayoutMigration {
    static func hasMigratedDocument(in defaults: UserDefaults) -> Bool {
        defaults.data(forKey: AppPreferences.Layout.dockLayoutV1) != nil
    }

    /// 从 primary 旧键 + Output 旧键构建布局；secondary 几何丢弃（v0 拍板）。
    static func buildFromLegacyKeys(defaults: UserDefaults) -> WindowDockLayout {
        var doc = WindowDockLayout.makeDefault()

        let showPreview = UserDefaultsStorage.bool(
            forKey: AppPreferences.Layout.showPreview,
            default: true,
            in: defaults
        )
        let showSnippets = UserDefaultsStorage.bool(
            forKey: AppPreferences.Layout.showSnippets,
            default: true,
            in: defaults
        )
        let showGit = UserDefaultsStorage.bool(
            forKey: AppPreferences.Layout.showGit,
            default: false,
            in: defaults
        )

        let previewCollapsed = UserDefaultsStorage.bool(
            forKey: AppPreferences.Panels.previewContentCollapsed,
            default: false,
            in: defaults
        )
        let snippetsCollapsed = UserDefaultsStorage.bool(
            forKey: AppPreferences.Panels.snippetsContentCollapsed,
            default: false,
            in: defaults
        )
        let gitCollapsed = UserDefaultsStorage.bool(
            forKey: AppPreferences.Panels.gitContentCollapsed,
            default: false,
            in: defaults
        )

        let trailingWidth = UserDefaultsStorage.double(
            forKey: AppPreferences.Layout.previewPanelWidth,
            default: 320,
            in: defaults
        )
        let splitRatio = UserDefaultsStorage.double(
            forKey: AppPreferences.Layout.previewSnippetsSplitRatio,
            default: 0.55,
            in: defaults
        )
        let gitHeight = UserDefaultsStorage.double(
            forKey: AppPreferences.Layout.gitPanelHeight,
            default: Double(GitPanelMetrics.defaultHeight),
            in: defaults
        )

        doc.instances.removeAll()
        var stackIDs: [PanelInstanceID] = []

        if showPreview {
            let preview = PanelInstance(
                id: DockStableInstanceID.preview,
                kind: .preview,
                isContentCollapsed: previewCollapsed,
                preferredSize: PanelSizeHint(heightRatio: splitRatio)
            )
            doc.upsertInstance(preview)
            stackIDs.append(preview.id)
        }

        if showSnippets {
            let snippets = PanelInstance(
                id: DockStableInstanceID.snippets,
                kind: .snippets,
                isContentCollapsed: snippetsCollapsed
            )
            doc.upsertInstance(snippets)
            stackIDs.append(snippets.id)
        }

        if showGit {
            let git = PanelInstance(
                id: DockStableInstanceID.git,
                kind: .git,
                isContentCollapsed: gitCollapsed,
                preferredSize: PanelSizeHint(heightPoints: gitHeight)
            )
            doc.upsertInstance(git)
            stackIDs.append(git.id)
        }

        if defaults.object(forKey: AppPreferences.Layout.lastRightPanelShowPreview) != nil {
            doc.lastTrailingDesired = TrailingDesiredSnapshot(
                preview: UserDefaultsStorage.bool(
                    forKey: AppPreferences.Layout.lastRightPanelShowPreview,
                    default: true,
                    in: defaults
                ),
                snippets: UserDefaultsStorage.bool(
                    forKey: AppPreferences.Layout.lastRightPanelShowSnippets,
                    default: true,
                    in: defaults
                ),
                git: UserDefaultsStorage.bool(
                    forKey: AppPreferences.Layout.lastRightPanelShowGit,
                    default: false,
                    in: defaults
                )
            )
        } else {
            var desired = TrailingDesiredSnapshot(
                preview: showPreview,
                snippets: showSnippets,
                git: showGit
            )
            if !desired.preview && !desired.snippets && !desired.git {
                desired = .default
            }
            doc.lastTrailingDesired = desired
        }

        doc.trailing = DockRegion(
            id: .trailing,
            isVisible: !stackIDs.isEmpty,
            hostMode: .stack,
            tabs: nil,
            stack: PanelStack(orderedIDs: stackIDs),
            columns: nil,
            regionSize: DockRegionSize(
                trailingWidth: trailingWidth,
                bottomHeight: nil,
                isBottomContentCollapsed: nil
            )
        )

        doc.trailingSizeCache = DockTrailingSizeCache(
            previewSnippetsSplitRatio: splitRatio,
            gitPanelHeight: gitHeight,
            previewCollapsed: previewCollapsed,
            snippetsCollapsed: snippetsCollapsed,
            gitCollapsed: gitCollapsed
        )

        let outputVisible = UserDefaultsStorage.bool(
            forKey: AppPreferences.Panels.outputVisible,
            default: false,
            in: defaults
        )
        let outputHeight = UserDefaultsStorage.double(
            forKey: AppPreferences.Panels.outputHeight,
            default: 200,
            in: defaults
        )
        let outputCollapsed = UserDefaultsStorage.bool(
            forKey: AppPreferences.Panels.outputContentCollapsed,
            default: false,
            in: defaults
        )

        let output = PanelInstance(id: DockStableInstanceID.output, kind: .output)
        doc.upsertInstance(output)
        doc.bottom = DockRegion(
            id: .bottom,
            isVisible: outputVisible,
            hostMode: .tabs,
            tabs: PanelTabGroup(orderedIDs: [output.id], selectedID: output.id),
            stack: nil,
            columns: nil,
            regionSize: DockRegionSize(
                trailingWidth: nil,
                bottomHeight: outputHeight,
                isBottomContentCollapsed: outputCollapsed
            )
        )

        let modeRaw = UserDefaultsStorage.string(
            forKey: AppPreferences.Layout.rightPanelMode,
            default: RightPanelMode.auto.rawValue,
            in: defaults
        )
        doc.rightPanelAutoHide = (RightPanelMode(rawValue: modeRaw) ?? .auto) == .auto

        return DockLayoutValidator.normalized(doc)
    }
}
