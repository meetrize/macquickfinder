import AppKit
import Combine
import FileList
import SwiftUI

/// 单窗口 UI 布局状态：运行期各窗口互不影响，写入 UserDefaults 时以最后一次操作为准。
/// 右侧面板显示模式：pinned 固定显示；auto 无选中时自动隐藏，有选中恢复上次显隐组合。
enum RightPanelMode: String, CaseIterable, Identifiable {
    case pinned
    case auto

    var id: String { rawValue }
}

extension Notification.Name {
    /// 设置页 / 工具栏切换右侧面板自动隐藏后广播，打开的窗口立刻同步。
    static let rightPanelModeDidChange = Notification.Name("rightPanelModeDidChange")
}

@MainActor
final class ExplorerWindowLayoutState: ObservableObject {
    /// 进程内唯一窗口布局令牌（Job 归属 / 关窗确认用，不持久化）。
    let layoutID = UUID()

    /// 窗口级停靠布局权威存储（P0）。
    let dockStore: WindowDockLayoutStore

    /// 主栏右栏；P0 起与 `secondaryChrome` 为同一实例（窗口级 trailing）。
    let primaryChrome: ExplorerPaneChromeState
    /// 副栏右栏；P0 与 primary 共享，双栏同步显隐/宽度。
    let secondaryChrome: ExplorerPaneChromeState

    /// 兼容旧调用：等同 `primaryChrome.showPreview`。
    var showPreview: Bool {
        get { primaryChrome.showPreview }
        set { primaryChrome.showPreview = newValue }
    }

    var showSnippets: Bool {
        get { primaryChrome.showSnippets }
        set { primaryChrome.showSnippets = newValue }
    }

    var showGit: Bool {
        get { primaryChrome.showGit }
        set { primaryChrome.showGit = newValue }
    }

    var previewPanelWidth: Double {
        get { primaryChrome.previewPanelWidth }
        set { primaryChrome.previewPanelWidth = newValue }
    }

    var previewSnippetsSplitRatio: Double {
        get { primaryChrome.previewSnippetsSplitRatio }
        set { primaryChrome.previewSnippetsSplitRatio = newValue }
    }

    var gitPanelHeight: Double {
        get { primaryChrome.gitPanelHeight }
        set { primaryChrome.gitPanelHeight = newValue }
    }

    var isSnippetsContentCollapsed: Bool {
        get { primaryChrome.isSnippetsContentCollapsed }
        set { primaryChrome.isSnippetsContentCollapsed = newValue }
    }

    var isPreviewContentCollapsed: Bool {
        get { primaryChrome.isPreviewContentCollapsed }
        set { primaryChrome.isPreviewContentCollapsed = newValue }
    }

    var isGitContentCollapsed: Bool {
        get { primaryChrome.isGitContentCollapsed }
        set { primaryChrome.isGitContentCollapsed = newValue }
    }

    /// 期望显隐（持久化的用户偏好）；生效状态见 `effectiveRightPanelVisibility(hasSelection:)`。
    @Published var rightPanelModeRaw: String {
        didSet {
            guard !isApplyingExternalRightPanelMode else { return }
            UserDefaultsStorage.set(rightPanelModeRaw, forKey: AppPreferences.Layout.rightPanelMode, in: defaults)
            dockStore.setRightPanelAutoHide((RightPanelMode(rawValue: rightPanelModeRaw) ?? .auto) == .auto)
        }
    }

    @Published private(set) var leftPanelModeRaw: String {
        didSet { UserDefaultsStorage.set(leftPanelModeRaw, forKey: AppPreferences.Layout.leftPanelMode, in: defaults) }
    }

    @Published private(set) var leftPanelLastVisibleModeRaw: String {
        didSet {
            UserDefaultsStorage.set(
                leftPanelLastVisibleModeRaw,
                forKey: AppPreferences.Layout.leftPanelLastVisibleMode,
                in: defaults
            )
        }
    }

    @Published private(set) var leftPanelSidebarWidth: Double {
        didSet {
            UserDefaultsStorage.set(
                leftPanelSidebarWidth,
                forKey: AppPreferences.Layout.leftPanelSidebarWidth,
                in: defaults
            )
        }
    }

    /// 底部停靠区是否显示（可含 Output 以外面板）。
    @Published var isBottomDockVisible: Bool {
        didSet {
            guard !isApplyingOutputFromStore else { return }
            dockStore.setOutputPanelVisible(isBottomDockVisible)
        }
    }

    @Published var outputPanelHeight: Double {
        didSet {
            guard !isApplyingOutputFromStore else { return }
            dockStore.setOutputPanelHeight(outputPanelHeight)
        }
    }

    @Published var isOutputPanelContentCollapsed: Bool {
        didSet {
            guard !isApplyingOutputFromStore else { return }
            dockStore.setOutputPanelContentCollapsed(isOutputPanelContentCollapsed)
        }
    }

    /// AI 面板铺满主内容区（遮挡文件列表 / 侧栏），底部停靠区仍保留。
    @Published var isAIFullscreen = false

    @Published private(set) var fileListViewModeRaw: String {
        didSet { UserDefaultsStorage.set(fileListViewModeRaw, forKey: AppPreferences.FileList.viewMode, in: defaults) }
    }

    @Published var thumbnailCellSize: Double {
        didSet { UserDefaultsStorage.set(thumbnailCellSize, forKey: AppPreferences.FileList.thumbnailCellSize, in: defaults) }
    }

    @Published var isDualPaneEnabled: Bool {
        didSet {
            // 持久化放到下一拍，避免开关双栏时与首帧布局抢主线程。
            let value = isDualPaneEnabled
            let defaults = self.defaults
            DispatchQueue.main.async {
                UserDefaultsStorage.set(value, forKey: AppPreferences.Layout.dualPaneEnabled, in: defaults)
            }
        }
    }

    /// 左栏宽度占比 0…1。
    @Published var dualPaneSplitRatio: Double {
        didSet {
            UserDefaultsStorage.set(
                dualPaneSplitRatio,
                forKey: AppPreferences.Layout.dualPaneSplitRatio,
                in: defaults
            )
        }
    }

    @Published var dualPaneSecondaryPath: String {
        didSet {
            UserDefaultsStorage.set(
                dualPaneSecondaryPath,
                forKey: AppPreferences.Layout.dualPaneSecondaryPath,
                in: defaults
            )
        }
    }

    private let defaults: UserDefaults
    private let leftPanelConstants = LeftPanelLayoutConstants()
    private var cancellables = Set<AnyCancellable>()
    /// 从 UserDefaults / 其它窗同步模式时跳过回写，避免通知环。
    private var isApplyingExternalRightPanelMode = false
    private var isApplyingOutputFromStore = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 崩溃恢复必须在读视图模式之前执行。
        ExplorerSessionRecovery.prepareLaunchIfNeeded(defaults: defaults)
        let dockStore = WindowDockLayoutStore(defaults: defaults)
        self.dockStore = dockStore
        // P0：双栏共享同一窗口级 trailing chrome。
        let sharedChrome = ExplorerPaneChromeState(store: dockStore, paneID: .primary)
        primaryChrome = sharedChrome
        secondaryChrome = sharedChrome
        let stored = Self.loadSnapshot(from: defaults, dockStore: dockStore)
        rightPanelModeRaw = stored.rightPanelModeRaw
        leftPanelModeRaw = stored.leftPanelModeRaw
        leftPanelLastVisibleModeRaw = stored.leftPanelLastVisibleModeRaw
        leftPanelSidebarWidth = stored.leftPanelSidebarWidth
        isApplyingOutputFromStore = true
        isBottomDockVisible = stored.isOutputPanelVisible
        outputPanelHeight = stored.outputPanelHeight
        isOutputPanelContentCollapsed = stored.isOutputPanelContentCollapsed
        isApplyingOutputFromStore = false
        fileListViewModeRaw = stored.fileListViewModeRaw
        thumbnailCellSize = stored.thumbnailCellSize
        isDualPaneEnabled = stored.isDualPaneEnabled
        dualPaneSplitRatio = stored.dualPaneSplitRatio
        dualPaneSecondaryPath = stored.dualPaneSecondaryPath
        observeChromeChanges()
        observeDockStoreOutputChanges()
        observeRightPanelModeDefaultsChanges()
    }

    func chrome(for paneID: ExplorerPaneID) -> ExplorerPaneChromeState {
        // 窗口级 trailing：任意栏返回同一 chrome。
        _ = paneID
        return primaryChrome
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

    private func observeChromeChanges() {
        primaryChrome.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    private func observeDockStoreOutputChanges() {
        dockStore.objectWillChange
            .sink { [weak self] _ in
                guard let self else { return }
                MainActor.assumeIsolated {
                    self.isApplyingOutputFromStore = true
                    self.isBottomDockVisible = self.dockStore.isBottomDockVisible
                    self.outputPanelHeight = self.dockStore.outputPanelHeight
                    self.isOutputPanelContentCollapsed = self.dockStore.isOutputPanelContentCollapsed
                    self.isApplyingOutputFromStore = false
                    if !self.dockStore.hasVisibleAI {
                        self.isAIFullscreen = false
                    }
                }
            }
            .store(in: &cancellables)
    }

    /// 设置页 / 其它窗口改了 `rightPanel.mode` 后，当前窗口立刻跟上。
    private func observeRightPanelModeDefaultsChanges() {
        NotificationCenter.default.publisher(for: .rightPanelModeDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncRightPanelModeFromDefaultsIfNeeded()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: defaults)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncRightPanelModeFromDefaultsIfNeeded()
            }
            .store(in: &cancellables)

        // `UserDefaults.standard` 的变更通知 object 有时为 nil，再听一份兜底。
        if defaults === UserDefaults.standard {
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: nil)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.syncRightPanelModeFromDefaultsIfNeeded()
                }
                .store(in: &cancellables)
        }
    }

    func syncRightPanelModeFromDefaultsIfNeeded() {
        let stored = UserDefaultsStorage.string(
            forKey: AppPreferences.Layout.rightPanelMode,
            default: RightPanelMode.auto.rawValue,
            in: defaults
        )
        guard rightPanelModeRaw != stored else { return }
        isApplyingExternalRightPanelMode = true
        rightPanelModeRaw = stored
        isApplyingExternalRightPanelMode = false
    }

    func toggleDualPaneEnabled() {
        isDualPaneEnabled.toggle()
    }

    func equalizeDualPaneSplit() {
        dualPaneSplitRatio = 0.5
    }

    var fileListViewMode: FileListViewMode {
        FileListViewMode(rawValue: fileListViewModeRaw) ?? .list
    }

    func setFileListViewMode(_ mode: FileListViewMode) {
        fileListViewModeRaw = mode.rawValue
    }

    var thumbnailCellSizeValue: CGFloat {
        get { CGFloat(thumbnailCellSize) }
        set { thumbnailCellSize = Double(newValue) }
    }

    var leftPanelMode: LeftPanelMode {
        LeftPanelMode(rawValue: leftPanelModeRaw) ?? .sidebar
    }

    var leftPanelLastVisibleMode: LeftPanelVisibleMode {
        LeftPanelVisibleMode(rawValue: leftPanelLastVisibleModeRaw) ?? .sidebar
    }

    var leftPanelSidebarWidthValue: CGFloat {
        CGFloat(leftPanelSidebarWidth)
    }

    var leftPanelVisibleWidth: CGFloat {
        switch leftPanelMode {
        case .sidebar:
            return leftPanelSidebarWidthValue
        case .rail:
            return leftPanelConstants.railWidth
        case .hidden:
            return 0
        }
    }

    func setLeftPanelMode(_ mode: LeftPanelMode) {
        leftPanelModeRaw = mode.rawValue
    }

    func setLeftPanelLastVisibleMode(_ mode: LeftPanelVisibleMode) {
        leftPanelLastVisibleModeRaw = mode.rawValue
    }

    func setLeftPanelSidebarWidth(_ width: CGFloat) {
        leftPanelSidebarWidth = Double(leftPanelConstants.clampedSidebarWidth(width))
    }

    func healLeftPanelSidebarWidth() {
        setLeftPanelSidebarWidth(leftPanelSidebarWidthValue)
    }

    func applyLeftPanelDrag(proposedWidth: CGFloat, baseWidth: CGFloat) {
        let result = LeftPanelStateMachine.applyDrag(
            proposedWidth: proposedWidth,
            currentMode: leftPanelMode,
            lastVisible: leftPanelLastVisibleMode,
            sidebarWidth: leftPanelSidebarWidthValue,
            constants: leftPanelConstants
        )
        setLeftPanelMode(result.mode)
        setLeftPanelLastVisibleMode(result.lastVisible)
        setLeftPanelSidebarWidth(result.sidebarWidth)
    }

    func toggleLeftPanelVisibility() {
        if leftPanelMode == .hidden {
            setLeftPanelMode(leftPanelLastVisibleMode.asPanelMode)
            if leftPanelMode == .sidebar {
                setLeftPanelSidebarWidth(leftPanelSidebarWidthValue)
            }
            return
        }

        if leftPanelMode == .sidebar {
            setLeftPanelLastVisibleMode(.sidebar)
        } else if leftPanelMode == .rail {
            setLeftPanelLastVisibleMode(.rail)
        }
        setLeftPanelMode(.hidden)
    }

    var rightPanelMode: RightPanelMode {
        RightPanelMode(rawValue: rightPanelModeRaw) ?? .auto
    }

    func setRightPanelMode(_ mode: RightPanelMode) {
        let previous = rightPanelModeRaw
        rightPanelModeRaw = mode.rawValue
        guard previous != mode.rawValue else { return }
        NotificationCenter.default.post(name: .rightPanelModeDidChange, object: nil)
    }

    /// 工具栏菜单：勾选 = 自动隐藏；取消勾选 = 一直显示。
    func toggleRightPanelAutoHide() {
        setRightPanelMode(rightPanelMode == .auto ? .pinned : .auto)
    }

    /// 生效的右侧显隐：pinned 直接透传期望值；auto 无选中时全部隐藏，有选中恢复期望组合。
    func effectiveRightPanelVisibility(hasSelection: Bool) -> (showPreview: Bool, showSnippets: Bool, showGit: Bool) {
        primaryChrome.effectiveRightPanelVisibility(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
    }

    func effectiveRightPanelVisibility(
        for paneID: ExplorerPaneID,
        hasSelection: Bool
    ) -> (showPreview: Bool, showSnippets: Bool, showGit: Bool) {
        chrome(for: paneID).effectiveRightPanelVisibility(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
    }

    func isRightPanelEffectivelyVisible(hasSelection: Bool) -> Bool {
        primaryChrome.isRightPanelEffectivelyVisible(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
    }

    func isRightPanelEffectivelyVisible(for paneID: ExplorerPaneID, hasSelection: Bool) -> Bool {
        chrome(for: paneID).isRightPanelEffectivelyVisible(
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
    }

    var isRightPanelVisible: Bool {
        primaryChrome.isRightPanelVisible
    }

    func toggleRightPanel() {
        primaryChrome.toggleRightPanel()
    }

    func toggleRightPanel(for paneID: ExplorerPaneID) {
        chrome(for: paneID).toggleRightPanel()
    }

    /// auto 且无选中时只改期望值（选中后生效），调用方可用返回值决定是否 toast 提示。
    /// - Returns: 面板是否实际可见变化（false 表示仅记住了偏好）。
    @discardableResult
    func setPreviewVisible(_ visible: Bool, hasSelection: Bool) -> Bool {
        primaryChrome.setPreviewVisible(visible, hasSelection: hasSelection, rightPanelMode: rightPanelMode)
    }

    @discardableResult
    func setPreviewVisible(
        _ visible: Bool,
        for paneID: ExplorerPaneID,
        hasSelection: Bool
    ) -> Bool {
        chrome(for: paneID).setPreviewVisible(
            visible,
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
    }

    @discardableResult
    func setSnippetsVisible(_ visible: Bool, hasSelection: Bool) -> Bool {
        primaryChrome.setSnippetsVisible(visible, hasSelection: hasSelection, rightPanelMode: rightPanelMode)
    }

    @discardableResult
    func setSnippetsVisible(
        _ visible: Bool,
        for paneID: ExplorerPaneID,
        hasSelection: Bool
    ) -> Bool {
        chrome(for: paneID).setSnippetsVisible(
            visible,
            hasSelection: hasSelection,
            rightPanelMode: rightPanelMode
        )
    }

    func toggleGitPanel() {
        primaryChrome.toggleGitPanel()
    }

    func toggleGitPanel(for paneID: ExplorerPaneID) {
        chrome(for: paneID).toggleGitPanel()
    }

    var gitPanelHeightValue: CGFloat {
        primaryChrome.gitPanelHeightValue
    }

    func setGitPanelHeight(_ height: CGFloat) {
        primaryChrome.setGitPanelHeight(height)
    }

    func toggleOutputPanel() {
        if dockStore.hasVisibleOutput {
            // 关掉标签本身；宿主空则 refreshRegionVisibility 隐藏底栏，勿只藏区留休眠槽。
            dockStore.closeKind(.output)
            syncOutputVisibilityFromDockStore()
        } else {
            let region = dockStore.document.preferredRegion(for: .output) ?? .bottom
            _ = focusOrCreatePanel(.output, defaultRegion: region)
        }
    }

    func toggleAIPanel() {
        if dockStore.hasVisibleAI {
            isAIFullscreen = false
            // 只关 AI 标签；不经由 isBottomDockVisible→setOutputPanelVisible，避免把终端 ensure 回来。
            dockStore.closeKind(.ai)
            syncOutputVisibilityFromDockStore()
        } else {
            let region = dockStore.document.preferredRegion(for: .ai) ?? .bottom
            _ = focusOrCreatePanel(.ai, defaultRegion: region)
        }
    }

    var hasVisibleAI: Bool { dockStore.hasVisibleAI }

    var isAIFullscreenBinding: Binding<Bool> {
        Binding(
            get: { self.isAIFullscreen },
            set: { self.setAIFullscreen($0) }
        )
    }

    func toggleAIFullscreen() {
        setAIFullscreen(!isAIFullscreen)
    }

    func setAIFullscreen(_ enabled: Bool) {
        if enabled {
            if !hasVisibleAI {
                let region = dockStore.document.preferredRegion(for: .ai) ?? .trailing
                _ = focusOrCreatePanel(.ai, defaultRegion: region)
            }
            primaryChrome.isAIContentCollapsed = false
            isAIFullscreen = true
        } else {
            isAIFullscreen = false
        }
    }

    @discardableResult
    func focusOrCreatePanel(_ kind: PanelKind, defaultRegion: DockRegionID) -> DockFocusResult {
        if kind == .output {
            dockStore.ensureSingleOutputInstance()
        }
        let result = dockStore.focusOrCreate(kind, defaultRegion: defaultRegion)
        syncOutputVisibilityFromDockStore()
        if kind == .output {
            isOutputPanelContentCollapsed = false
            JobStore.shared.ensureShellSessionIfNeeded()
        }
        return result
    }

    func movePanel(_ kind: PanelKind, to region: DockRegionID) {
        _ = dockStore.moveKind(kind, to: region)
        syncOutputVisibilityFromDockStore()
        if kind == .output {
            JobStore.shared.ensureShellSessionIfNeeded()
        }
    }

    /// 显示/聚焦终端（单实例）；不再新建第二个 Output。
    func addOutputPanel(in region: DockRegionID = .bottom) {
        _ = focusOrCreatePanel(.output, defaultRegion: region)
    }

    var hasVisibleOutput: Bool { dockStore.hasVisibleOutput }

    func syncOutputVisibilityFromDockStore() {
        isApplyingOutputFromStore = true
        isBottomDockVisible = dockStore.isBottomDockVisible
        outputPanelHeight = dockStore.outputPanelHeight
        isOutputPanelContentCollapsed = dockStore.isOutputPanelContentCollapsed
        isApplyingOutputFromStore = false
    }

    func recordLastOpenedPath(_ path: String) {
        let standardized = (path as NSString).standardizingPath
        UserDefaultsStorage.set(standardized, forKey: AppPreferences.Layout.lastOpenedPath, in: defaults)
    }

    static func restoredLastOpenedPath(defaults: UserDefaults = .standard) -> String {
        let trimmed = UserDefaultsStorage.string(
            forKey: AppPreferences.Layout.lastOpenedPath,
            default: "",
            in: defaults
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FileManager.default.homeDirectoryForCurrentUser.path
        }
        let standardized = (trimmed as NSString).standardizingPath
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: standardized, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return standardized
        }
        return FileManager.default.homeDirectoryForCurrentUser.path
    }

    private struct Snapshot {
        var rightPanelModeRaw: String
        var leftPanelModeRaw: String
        var leftPanelLastVisibleModeRaw: String
        var leftPanelSidebarWidth: Double
        var isOutputPanelVisible: Bool
        var outputPanelHeight: Double
        var isOutputPanelContentCollapsed: Bool
        var fileListViewModeRaw: String
        var thumbnailCellSize: Double
        var isDualPaneEnabled: Bool
        var dualPaneSplitRatio: Double
        var dualPaneSecondaryPath: String
    }

    private static func loadSnapshot(
        from defaults: UserDefaults,
        dockStore: WindowDockLayoutStore
    ) -> Snapshot {
        Snapshot(
            rightPanelModeRaw: UserDefaultsStorage.string(
                forKey: AppPreferences.Layout.rightPanelMode,
                default: RightPanelMode.auto.rawValue,
                in: defaults
            ),
            leftPanelModeRaw: UserDefaultsStorage.string(
                forKey: AppPreferences.Layout.leftPanelMode,
                default: LeftPanelMode.sidebar.rawValue,
                in: defaults
            ),
            leftPanelLastVisibleModeRaw: UserDefaultsStorage.string(
                forKey: AppPreferences.Layout.leftPanelLastVisibleMode,
                default: LeftPanelVisibleMode.sidebar.rawValue,
                in: defaults
            ),
            leftPanelSidebarWidth: UserDefaultsStorage.double(
                forKey: AppPreferences.Layout.leftPanelSidebarWidth,
                default: 240,
                in: defaults
            ),
            isOutputPanelVisible: dockStore.isBottomDockVisible,
            outputPanelHeight: dockStore.outputPanelHeight,
            isOutputPanelContentCollapsed: dockStore.isOutputPanelContentCollapsed,
            fileListViewModeRaw: UserDefaultsStorage.string(
                forKey: AppPreferences.FileList.viewMode,
                default: FileListViewMode.list.rawValue,
                in: defaults
            ),
            thumbnailCellSize: UserDefaultsStorage.double(
                forKey: AppPreferences.FileList.thumbnailCellSize,
                default: Double(FileListThumbnailMetrics.defaultCellSize),
                in: defaults
            ),
            isDualPaneEnabled: UserDefaultsStorage.bool(
                forKey: AppPreferences.Layout.dualPaneEnabled,
                default: false,
                in: defaults
            ),
            dualPaneSplitRatio: {
                let raw = UserDefaultsStorage.double(
                    forKey: AppPreferences.Layout.dualPaneSplitRatio,
                    default: 0.5,
                    in: defaults
                )
                return min(max(raw, 0.2), 0.8)
            }(),
            dualPaneSecondaryPath: UserDefaultsStorage.string(
                forKey: AppPreferences.Layout.dualPaneSecondaryPath,
                default: "",
                in: defaults
            )
        )
    }
}

@MainActor
final class ActiveWindowLayoutCenter: ObservableObject {
    static let shared = ActiveWindowLayoutCenter()

    private let layouts = NSHashTable<ExplorerWindowLayoutState>.weakObjects()
    private var keyLayoutObservation: AnyCancellable?

    weak var keyWindowLayout: ExplorerWindowLayoutState? {
        didSet {
            guard keyWindowLayout !== oldValue else { return }
            keyLayoutObservation?.cancel()
            keyLayoutObservation = keyWindowLayout?.objectWillChange
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.objectWillChange.send()
                }
            objectWillChange.send()
        }
    }

    private init() {}

    func register(_ layout: ExplorerWindowLayoutState) {
        layouts.add(layout)
    }

    /// 解析应展开输出面板的窗口 layout：优先显式传入，其次 key 窗口，最后任一已注册窗口。
    func resolveLayoutForOutputPanel(preferred: ExplorerWindowLayoutState? = nil) -> ExplorerWindowLayoutState? {
        if let preferred { return preferred }
        if let keyWindowLayout { return keyWindowLayout }
        return layouts.allObjects.first
    }

    func showOutputPanel(on layout: ExplorerWindowLayoutState) {
        _ = layout.focusOrCreatePanel(.output, defaultRegion: .bottom)
    }

    func hideOutputPanel(on layout: ExplorerWindowLayoutState) {
        layout.isBottomDockVisible = false
    }

    func hideOutputPanelOnAllWindows() {
        for layout in layouts.allObjects {
            layout.isBottomDockVisible = false
        }
    }
}

struct WindowLayoutCommands {
    var showPreview: Bool
    var showSnippets: Bool
    var showGit: Bool
    var isBottomDockVisible: Bool
    var hasVisibleAI: Bool
    var toggleLeftPanel: () -> Void
    var toggleRightPanel: () -> Void
    var togglePreview: () -> Void
    var toggleSnippets: () -> Void
    var toggleGit: () -> Void
    var toggleOutputPanel: () -> Void
    var toggleAIPanel: () -> Void
}

struct WindowLayoutCommandsKey: FocusedValueKey {
    typealias Value = WindowLayoutCommands
}

extension FocusedValues {
    var windowLayoutCommands: WindowLayoutCommands? {
        get { self[WindowLayoutCommandsKey.self] }
        set { self[WindowLayoutCommandsKey.self] = newValue }
    }
}

struct WindowKeyLayoutTracker: NSViewRepresentable {
    let layout: ExplorerWindowLayoutState

    func makeNSView(context: Context) -> NSView {
        let view = TrackerView()
        view.layout = layout
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? TrackerView else { return }
        view.layout = layout
        view.syncKeyWindowRegistration()
    }

    final class TrackerView: NSView {
        var layout: ExplorerWindowLayoutState?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObservers()
            guard let window else { return }
            guard let layout else { return }

            ActiveWindowLayoutCenter.shared.register(layout)
            WindowSnapCoordinator.shared.register(window: window)

            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.registerAsKeyWindow()
                    WindowSnapCoordinator.shared.handleWindowDidBecomeKey(window)
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.unregisterIfKeyWindow()
            })
            observers.append(center.addObserver(
                forName: NSWindow.didMoveNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    WindowSnapCoordinator.shared.handleWindowDidMove(window)
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didResizeNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    WindowSnapCoordinator.shared.handleWindowDidResize(window)
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    WindowSnapCoordinator.shared.handleWindowWillClose(window)
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didMiniaturizeNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    WindowSnapCoordinator.shared.handleWindowDidMiniaturize(window)
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didDeminiaturizeNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    WindowSnapCoordinator.shared.handleWindowDidDeminiaturize(window)
                }
            })

            syncKeyWindowRegistration()
        }

        func syncKeyWindowRegistration() {
            guard let window, window.isKeyWindow else { return }
            registerAsKeyWindow()
            WindowSnapCoordinator.shared.handleWindowDidBecomeKey(window)
        }

        private func registerAsKeyWindow() {
            guard let layout else { return }
            ActiveWindowLayoutCenter.shared.keyWindowLayout = layout
        }

        private func unregisterIfKeyWindow() {
            guard let layout else { return }
            if ActiveWindowLayoutCenter.shared.keyWindowLayout === layout {
                ActiveWindowLayoutCenter.shared.keyWindowLayout = nil
            }
        }

        private func removeObservers() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers.removeAll()
        }

        deinit {
            removeObservers()
        }
    }
}
