import Combine
import Foundation
import SwiftUI

/// 右侧面板（预览 / 片段 / Git）的显隐、宽度与折叠态。
/// P0 起以 `WindowDockLayoutStore` 为权威持久化；窗口级共享一份（双栏读同一 chrome）。
@MainActor
final class ExplorerPaneChromeState: ObservableObject {
    /// 历史字段：P0 起双栏共用同一实例，paneID 仅用于调试/日志。
    let paneID: ExplorerPaneID

    @Published var showPreview: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setShowPreview(showPreview)
        }
    }

    @Published var showSnippets: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setShowSnippets(showSnippets)
        }
    }

    @Published var showGit: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setShowGit(showGit)
        }
    }

    @Published var previewPanelWidth: Double {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setPreviewPanelWidth(previewPanelWidth)
        }
    }

    @Published var previewSnippetsSplitRatio: Double {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setPreviewSnippetsSplitRatio(previewSnippetsSplitRatio)
        }
    }

    @Published var gitPanelHeight: Double {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setGitPanelHeight(gitPanelHeight)
        }
    }

    @Published var isPreviewContentCollapsed: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setPreviewContentCollapsed(isPreviewContentCollapsed)
        }
    }

    @Published var isSnippetsContentCollapsed: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setSnippetsContentCollapsed(isSnippetsContentCollapsed)
        }
    }

    @Published var isGitContentCollapsed: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setGitContentCollapsed(isGitContentCollapsed)
        }
    }

    @Published var isAIContentCollapsed: Bool {
        didSet {
            guard !isApplyingFromStore else { return }
            store.setAIContentCollapsed(isAIContentCollapsed)
        }
    }

    /// P1：右侧宿主模式（stack / tabs）。
    @Published private(set) var trailingHostMode: PanelHostMode = .stack
    @Published private(set) var trailingOrderedKinds: [PanelKind] = []
    @Published private(set) var trailingOrderedIDs: [PanelInstanceID] = []
    @Published private(set) var selectedTrailingKind: PanelKind?
    @Published private(set) var selectedTrailingInstanceID: PanelInstanceID?

    /// P4 拖放：与布局 Store 同一实例。
    var dockStore: WindowDockLayoutStore { store }

    private let store: WindowDockLayoutStore
    private var isApplyingFromStore = false
    private var cancellables = Set<AnyCancellable>()

    init(store: WindowDockLayoutStore, paneID: ExplorerPaneID = .primary) {
        self.store = store
        self.paneID = paneID
        showPreview = store.showPreview
        showSnippets = store.showSnippets
        showGit = store.showGit
        previewPanelWidth = store.previewPanelWidth
        previewSnippetsSplitRatio = store.previewSnippetsSplitRatio
        gitPanelHeight = store.gitPanelHeight
        isPreviewContentCollapsed = store.isPreviewContentCollapsed
        isSnippetsContentCollapsed = store.isSnippetsContentCollapsed
        isGitContentCollapsed = store.isGitContentCollapsed
        isAIContentCollapsed = store.isAIContentCollapsed
        trailingHostMode = store.trailingHostMode
        trailingOrderedKinds = store.trailingOrderedKinds
        trailingOrderedIDs = store.trailingOrderedIDs
        selectedTrailingKind = store.selectedTrailingKind
        selectedTrailingInstanceID = store.document.trailing.tabs?.selectedID
            ?? store.trailingOrderedIDs.first

        // 不要 receive(on:)：Store 已在 MainActor，立即 pull 避免 trailingOrderedKinds 等状态滞后一拍。
        store.objectWillChange
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pullFromStore()
                }
            }
            .store(in: &cancellables)
    }

    /// 测试 / 迁移辅助：无共享 store 时用独立 suite 构造。
    convenience init(
        paneID: ExplorerPaneID,
        defaults: UserDefaults = .standard,
        seedFromPrimary: Bool = true
    ) {
        // seedFromPrimary 在 P0 已无意义（窗口级布局）；保留参数以免旧测试签名断裂。
        _ = seedFromPrimary
        let store = WindowDockLayoutStore(defaults: defaults)
        self.init(store: store, paneID: paneID)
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
        if effective.showPreview || effective.showSnippets || effective.showGit {
            return true
        }
        // Output / AI 在 trailing 时右栏也应显示（不依赖选中 / Preview 显隐）。
        return trailingOrderedKinds.contains(.output)
            || trailingOrderedKinds.contains(.ai)
    }

    func toggleRightPanel() {
        if isRightPanelVisible {
            store.persistLastCombination(preview: showPreview, snippets: showSnippets, git: showGit)
            showPreview = false
            showSnippets = false
            showGit = false
        } else {
            let restored = store.loadLastCombination()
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

    func setTrailingHostMode(_ mode: PanelHostMode) {
        store.setTrailingHostMode(mode)
    }

    func selectTrailingKind(_ kind: PanelKind) {
        store.selectTrailingKind(kind)
    }

    func moveTrailingKind(_ kind: PanelKind, offset: Int) {
        store.moveTrailingKind(kind, offset: offset)
    }

    func reorderTrailingKinds(_ kinds: [PanelKind]) {
        store.reorderTrailingKinds(kinds)
    }

    func moveKindToBottom(_ kind: PanelKind) {
        _ = store.moveKind(kind, to: .bottom)
    }

    func moveKindToTrailing(_ kind: PanelKind) {
        _ = store.moveKind(kind, to: .trailing)
    }

    func moveInstanceToBottom(_ id: PanelInstanceID) {
        _ = store.moveInstance(id, to: .bottom, before: nil)
    }

    func selectTrailingInstance(_ id: PanelInstanceID) {
        store.focusInstance(id, in: .trailing)
    }

    func kind(forInstance id: PanelInstanceID) -> PanelKind? {
        store.document.instance(for: id)?.kind
    }

    private func pullFromStore() {
        isApplyingFromStore = true
        showPreview = store.showPreview
        showSnippets = store.showSnippets
        showGit = store.showGit
        previewPanelWidth = store.previewPanelWidth
        previewSnippetsSplitRatio = store.previewSnippetsSplitRatio
        gitPanelHeight = store.gitPanelHeight
        isPreviewContentCollapsed = store.isPreviewContentCollapsed
        isSnippetsContentCollapsed = store.isSnippetsContentCollapsed
        isGitContentCollapsed = store.isGitContentCollapsed
        isAIContentCollapsed = store.isAIContentCollapsed
        trailingHostMode = store.trailingHostMode
        trailingOrderedKinds = store.trailingOrderedKinds
        trailingOrderedIDs = store.trailingOrderedIDs
        selectedTrailingKind = store.selectedTrailingKind
        selectedTrailingInstanceID = store.document.trailing.tabs?.selectedID
            ?? store.trailingOrderedIDs.first
        isApplyingFromStore = false
        objectWillChange.send()
    }
}

extension PanelKind {
    /// 右/底停靠标签共用标题。Output 显示为「终端」。
    var tabTitle: String {
        switch self {
        case .preview: return L10n.Preview.title
        case .snippets: return L10n.Snippets.title
        case .git: return L10n.Git.Panel.title
        case .output: return L10n.Dock.Panel.terminal
        case .ai: return L10n.Dock.Panel.ai
        }
    }

    var trailingTabTitle: String { tabTitle }
    var bottomTabTitle: String { tabTitle }
}
