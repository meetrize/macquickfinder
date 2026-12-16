import Combine
import Foundation
import SwiftUI

/// 单栏右侧面板（预览 / 片段 / Git）的显隐、宽度与折叠态；按栏持久化。
@MainActor
final class ExplorerPaneChromeState: ObservableObject {
    let paneID: ExplorerPaneID

    @Published var showPreview: Bool {
        didSet { persist(showPreview, key: keys.showPreview) }
    }

    @Published var showSnippets: Bool {
        didSet { persist(showSnippets, key: keys.showSnippets) }
    }

    @Published var showGit: Bool {
        didSet { persist(showGit, key: keys.showGit) }
    }

    @Published var previewPanelWidth: Double {
        didSet { persist(previewPanelWidth, key: keys.previewPanelWidth) }
    }

    @Published var previewSnippetsSplitRatio: Double {
        didSet { persist(previewSnippetsSplitRatio, key: keys.previewSnippetsSplitRatio) }
    }

    @Published var gitPanelHeight: Double {
        didSet { persist(gitPanelHeight, key: keys.gitPanelHeight) }
    }

    @Published var isPreviewContentCollapsed: Bool {
        didSet { persist(isPreviewContentCollapsed, key: keys.previewContentCollapsed) }
    }

    @Published var isSnippetsContentCollapsed: Bool {
        didSet { persist(isSnippetsContentCollapsed, key: keys.snippetsContentCollapsed) }
    }

    @Published var isGitContentCollapsed: Bool {
        didSet { persist(isGitContentCollapsed, key: keys.gitContentCollapsed) }
    }

    private let defaults: UserDefaults
    private let keys: KeySet

    /// - Parameter seedFromPrimary: secondary 首次启动时若无独立键，从 primary（无后缀窗口键）拷贝一次。
    init(
        paneID: ExplorerPaneID,
        defaults: UserDefaults = .standard,
        seedFromPrimary: Bool = true
    ) {
        self.paneID = paneID
        self.defaults = defaults
        self.keys = KeySet(paneID: paneID)

        if paneID == .secondary, seedFromPrimary {
            Self.seedSecondaryFromPrimaryIfNeeded(defaults: defaults)
        }

        showPreview = UserDefaultsStorage.bool(
            forKey: keys.showPreview,
            default: true,
            in: defaults
        )
        showSnippets = UserDefaultsStorage.bool(
            forKey: keys.showSnippets,
            default: true,
            in: defaults
        )
        showGit = UserDefaultsStorage.bool(
            forKey: keys.showGit,
            default: false,
            in: defaults
        )
        previewPanelWidth = UserDefaultsStorage.double(
            forKey: keys.previewPanelWidth,
            default: 320,
            in: defaults
        )
        previewSnippetsSplitRatio = UserDefaultsStorage.double(
            forKey: keys.previewSnippetsSplitRatio,
            default: 0.55,
            in: defaults
        )
        gitPanelHeight = UserDefaultsStorage.double(
            forKey: keys.gitPanelHeight,
            default: Double(GitPanelMetrics.defaultHeight),
            in: defaults
        )
        isPreviewContentCollapsed = UserDefaultsStorage.bool(
            forKey: keys.previewContentCollapsed,
            default: false,
            in: defaults
        )
        isSnippetsContentCollapsed = UserDefaultsStorage.bool(
            forKey: keys.snippetsContentCollapsed,
            default: false,
            in: defaults
        )
        isGitContentCollapsed = UserDefaultsStorage.bool(
            forKey: keys.gitContentCollapsed,
            default: false,
            in: defaults
        )
    }

    var gitPanelHeightValue: CGFloat { CGFloat(gitPanelHeight) }

    func setGitPanelHeight(_ height: CGFloat) {
        gitPanelHeight = Double(height)
    }

    var showPreviewBinding: Binding<Bool> {
        Binding(get: { self.showPreview }, set: { self.showPreview = $0 })
    }

    var showSnippetsBinding: Binding<Bool> {
        Binding(get: { self.showSnippets }, set: { self.showSnippets = $0 })
    }

    var showGitBinding: Binding<Bool> {
        Binding(get: { self.showGit }, set: { self.showGit = $0 })
    }

    var isRightPanelVisible: Bool {
        showPreview || showSnippets || showGit
    }

    func effectiveRightPanelVisibility(
        hasSelection: Bool,
        rightPanelMode: RightPanelMode
    ) -> (showPreview: Bool, showSnippets: Bool, showGit: Bool) {
        guard rightPanelMode == .pinned || hasSelection else {
            return (false, false, false)
        }
        return (showPreview, showSnippets, showGit)
    }

    func isRightPanelEffectivelyVisible(
        hasSelection: Bool,
        rightPanelMode: RightPanelMode
    ) -> Bool {
        let effective = effectiveRightPanelVisibility(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
        return effective.showPreview || effective.showSnippets || effective.showGit
    }

    func toggleRightPanel() {
        if isRightPanelVisible {
            persistLastCombination(preview: showPreview, snippets: showSnippets, git: showGit)
            showPreview = false
            showSnippets = false
            showGit = false
        } else {
            let restored = loadLastCombination()
            showPreview = restored.preview
            showSnippets = restored.snippets
            showGit = restored.git
            if !isRightPanelVisible {
                showPreview = true
                showSnippets = true
            }
        }
    }

    @discardableResult
    func setPreviewVisible(_ visible: Bool, hasSelection: Bool, rightPanelMode: RightPanelMode) -> Bool {
        showPreview = visible
        return rightPanelMode == .pinned || hasSelection
    }

    @discardableResult
    func setSnippetsVisible(_ visible: Bool, hasSelection: Bool, rightPanelMode: RightPanelMode) -> Bool {
        showSnippets = visible
        return rightPanelMode == .pinned || hasSelection
    }

    func toggleGitPanel() {
        showGit.toggle()
    }

    // MARK: - Persistence helpers

    private func persist(_ value: Bool, key: String) {
        UserDefaultsStorage.set(value, forKey: key, in: defaults)
    }

    private func persist(_ value: Double, key: String) {
        UserDefaultsStorage.set(value, forKey: key, in: defaults)
    }

    private func persistLastCombination(preview: Bool, snippets: Bool, git: Bool) {
        UserDefaultsStorage.set(preview, forKey: keys.lastShowPreview, in: defaults)
        UserDefaultsStorage.set(snippets, forKey: keys.lastShowSnippets, in: defaults)
        UserDefaultsStorage.set(git, forKey: keys.lastShowGit, in: defaults)
    }

    private func loadLastCombination() -> (preview: Bool, snippets: Bool, git: Bool) {
        (
            UserDefaultsStorage.bool(forKey: keys.lastShowPreview, default: true, in: defaults),
            UserDefaultsStorage.bool(forKey: keys.lastShowSnippets, default: true, in: defaults),
            UserDefaultsStorage.bool(forKey: keys.lastShowGit, default: false, in: defaults)
        )
    }

    /// secondary 首次：把窗口级（primary）右栏偏好拷到 secondary 键，避免副栏全默认开预览。
    private static func seedSecondaryFromPrimaryIfNeeded(defaults: UserDefaults) {
        let marker = AppPreferences.Layout.Pane.secondarySeeded
        guard defaults.object(forKey: marker) == nil else { return }

        let pairs: [(String, String)] = [
            (AppPreferences.Layout.showPreview, AppPreferences.Layout.Pane.secondaryShowPreview),
            (AppPreferences.Layout.showSnippets, AppPreferences.Layout.Pane.secondaryShowSnippets),
            (AppPreferences.Layout.showGit, AppPreferences.Layout.Pane.secondaryShowGit),
            (AppPreferences.Layout.previewPanelWidth, AppPreferences.Layout.Pane.secondaryPreviewPanelWidth),
            (AppPreferences.Layout.previewSnippetsSplitRatio, AppPreferences.Layout.Pane.secondaryPreviewSnippetsSplitRatio),
            (AppPreferences.Layout.gitPanelHeight, AppPreferences.Layout.Pane.secondaryGitPanelHeight),
            (AppPreferences.Panels.previewContentCollapsed, AppPreferences.Layout.Pane.secondaryPreviewContentCollapsed),
            (AppPreferences.Panels.snippetsContentCollapsed, AppPreferences.Layout.Pane.secondarySnippetsContentCollapsed),
            (AppPreferences.Panels.gitContentCollapsed, AppPreferences.Layout.Pane.secondaryGitContentCollapsed),
            (AppPreferences.Layout.lastRightPanelShowPreview, AppPreferences.Layout.Pane.secondaryLastShowPreview),
            (AppPreferences.Layout.lastRightPanelShowSnippets, AppPreferences.Layout.Pane.secondaryLastShowSnippets),
            (AppPreferences.Layout.lastRightPanelShowGit, AppPreferences.Layout.Pane.secondaryLastShowGit),
        ]
        for (from, to) in pairs {
            if defaults.object(forKey: to) == nil, let value = defaults.object(forKey: from) {
                defaults.set(value, forKey: to)
            }
        }
        defaults.set(true, forKey: marker)
    }

    private struct KeySet {
        let showPreview: String
        let showSnippets: String
        let showGit: String
        let previewPanelWidth: String
        let previewSnippetsSplitRatio: String
        let gitPanelHeight: String
        let previewContentCollapsed: String
        let snippetsContentCollapsed: String
        let gitContentCollapsed: String
        let lastShowPreview: String
        let lastShowSnippets: String
        let lastShowGit: String

        init(paneID: ExplorerPaneID) {
            switch paneID {
            case .primary:
                // 主栏沿用历史无后缀键，单栏体验与旧版一致。
                showPreview = AppPreferences.Layout.showPreview
                showSnippets = AppPreferences.Layout.showSnippets
                showGit = AppPreferences.Layout.showGit
                previewPanelWidth = AppPreferences.Layout.previewPanelWidth
                previewSnippetsSplitRatio = AppPreferences.Layout.previewSnippetsSplitRatio
                gitPanelHeight = AppPreferences.Layout.gitPanelHeight
                previewContentCollapsed = AppPreferences.Panels.previewContentCollapsed
                snippetsContentCollapsed = AppPreferences.Panels.snippetsContentCollapsed
                gitContentCollapsed = AppPreferences.Panels.gitContentCollapsed
                lastShowPreview = AppPreferences.Layout.lastRightPanelShowPreview
                lastShowSnippets = AppPreferences.Layout.lastRightPanelShowSnippets
                lastShowGit = AppPreferences.Layout.lastRightPanelShowGit
            case .secondary:
                showPreview = AppPreferences.Layout.Pane.secondaryShowPreview
                showSnippets = AppPreferences.Layout.Pane.secondaryShowSnippets
                showGit = AppPreferences.Layout.Pane.secondaryShowGit
                previewPanelWidth = AppPreferences.Layout.Pane.secondaryPreviewPanelWidth
                previewSnippetsSplitRatio = AppPreferences.Layout.Pane.secondaryPreviewSnippetsSplitRatio
                gitPanelHeight = AppPreferences.Layout.Pane.secondaryGitPanelHeight
                previewContentCollapsed = AppPreferences.Layout.Pane.secondaryPreviewContentCollapsed
                snippetsContentCollapsed = AppPreferences.Layout.Pane.secondarySnippetsContentCollapsed
                gitContentCollapsed = AppPreferences.Layout.Pane.secondaryGitContentCollapsed
                lastShowPreview = AppPreferences.Layout.Pane.secondaryLastShowPreview
                lastShowSnippets = AppPreferences.Layout.Pane.secondaryLastShowSnippets
                lastShowGit = AppPreferences.Layout.Pane.secondaryLastShowGit
            }
        }
    }
}
