import AppKit
import SwiftUI

struct ExplorerTabBarState: Equatable {
    var isVisible: Bool
    var tabCount: Int
    var isTabbingAvailable: Bool

    static let unavailable = ExplorerTabBarState(isVisible: false, tabCount: 1, isTabbingAvailable: false)

    var canToggle: Bool {
        isTabbingAvailable && tabCount <= 1
    }
}

/// 管理 Explorer 主窗口的标签页合并、新窗口与标签总览。
@MainActor
final class ExplorerWindowTabCenter: ObservableObject {
    static let shared = ExplorerWindowTabCenter()

    enum OpenMode {
        case newWindow
    }

    struct PendingMainTabNavigation {
        let path: String
        let selectionPath: String?
        /// 源标签当前目录列表；新标签首屏可直接展示，无需等待磁盘枚举。
        let itemsSnapshot: [FileItem]?
    }

    private struct PendingNewTab {
        /// 短生命周期 pending：用强引用，避免 weak 在合并前变 nil 导致「开了窗却永不 merge」。
        let sourceWindow: NSWindow
        let sceneKind: ExplorerWindowSceneKind
        let path: String
        let selectionPath: String?
        let itemsSnapshot: [FileItem]?
        let activatesTab: Bool
        /// 外部 Reveal：合并后长抑制 + prune 游离窗；普通 ⌘T / 系统「+」用短抑制，避免隔次失败。
        let isExternalReveal: Bool
    }

    /// 系统标签栏「+」处理结果。
    enum SystemNewTabAction {
        /// 已写入 pending，调用方应触发系统默认建窗（或保留已有壳）。
        case createWithOriginal
        /// 抑制期内 / 重复请求：吞掉，勿再建窗。
        case swallow
        /// 非 Explorer 浏览窗：交给系统默认。
        case passThrough
    }

    private struct PendingOpen {
        weak var sourceWindow: NSWindow?
        let mode: OpenMode
    }

    private var pendingNewTab: PendingNewTab?
    private var pendingOpen: PendingOpen?
    private var windowPaths: [ObjectIdentifier: String] = [:]
    private var windowSceneKinds: [ObjectIdentifier: ExplorerWindowSceneKind] = [:]
    /// 主场景新建标签时，新窗口 `ContentView` 在挂载 `hostWindow` 后读取并清除。
    private var pendingMainTabNavigations: [ObjectIdentifier: PendingMainTabNavigation] = [:]
    /// 已合并为标签、需吞掉随后多余的 orderFront，避免激活/失焦闪动。
    private var suppressOrderFrontWindowIDs: Set<ObjectIdentifier> = []
    /// 合并后主动 reveal 时放行 orderFront，避免被自己的拦截吞掉。
    private var isRevealingMergedTab = false
    /// 程序化 openNewTab 后的短窗口：忽略系统 `newWindowForTab`，否则会叠出第二个同路径空选中标签。
    private var ignoreSystemNewWindowForTabUntil: Date?
    /// 外部 Reveal 等程序化开标签世代：只允许一个新窗，其余立即关闭。
    private var programmaticTabGeneration: ProgrammaticTabGeneration?
    /// 合并/收起标签栏期间锁定外框，阻止系统把窗口撑高造成闪动。
    private var frameLock: (frame: NSRect, windowTokens: Set<ObjectIdentifier>, groupTokens: Set<ObjectIdentifier>)?
    private var frameLockReleaseWorkItem: DispatchWorkItem?
    /// 防止 attemptTabMerge 与 interceptOrderFront 双进入 merge。
    private var isMergingNewTab = false
    /// 最近一次外部 Reveal 合并成功的新标签（同目录多标签时不能靠 path 查找，会命中旧标签）。
    private weak var lastMergedRevealWindow: NSWindow?
    /// 最近一次外部 Reveal 合并完成时间；用于挡住紧随其后的系统壳「误收养为 +」。
    private var lastExternalRevealMergedAt: Date?
    /// 合并 force 激活重试，避免外层多次 forceFrontmost 叠出几十次 orderFront。
    private var forceActivateGeneration: UInt = 0
    private var forceActivateWindowID: ObjectIdentifier?

    @Published private(set) var tabBarRevision: UInt = 0
    private var notificationObservers: [NSObjectProtocol] = []
    private var tabDoubleClickMonitor: Any?
    private var tabRightClickMonitor: Any?

    /// 外部 odoc/Reveal 投递期间：禁止再冒出 untitled / restored 主窗。
    private var suppressSurplusRestoredWindowsUntil: Date?
    /// 系统「+」bridge 兜底；Reveal 到来时必须取消，避免双开/误杀 Reveal 窗。
    private var systemPlusBridgeFallbackWorkItem: DispatchWorkItem?
    private var pendingNewTabSafetyWorkItem: DispatchWorkItem?

    private struct ProgrammaticTabGeneration {
        let id: UUID
        weak var anchor: NSWindow?
        let targetPath: String
        let preexistingWindowIDs: Set<ObjectIdentifier>
        var allowedNewWindowIDs: Set<ObjectIdentifier>
        var expiresAt: Date
    }

    private init() {
        installTabDoubleClickMonitor()
        installTabRightClickMonitor()
        NSWindowSnapFrameHook.installIfNeeded()
        let center = NotificationCenter.default
        // 不在 didBecomeKey 时 bump：同组切标签不改 tab 数/可见性，却会触发各窗 SwiftUI 刷新拖慢首帧。
        notificationObservers = [
            center.addObserver(forName: NSWindow.didResizeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.bumpTabBarRevision() }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                Task { @MainActor in
                    let id = ObjectIdentifier(window)
                    self?.windowPaths.removeValue(forKey: id)
                    self?.windowSceneKinds.removeValue(forKey: id)
                    // 关闭后标签组可能只剩 1 个：等系统更新完再隐藏标签栏。
                    self?.scheduleHideTabBarIfSingleTab(relatedTo: window)
                    // 关回单标签时回收进程级缓存，恢复接近冷启动的响应。
                    TabResourceGovernor.recoverIfSingleExplorerTabRemains(excluding: window)
                }
            },
        ]
    }

    func registerWindow(_ window: NSWindow, path: String, sceneKind: ExplorerWindowSceneKind) {
        let id = ObjectIdentifier(window)
        let standardized = ExternalSelectionPathMatcher.standardizedPath(path)
        windowPaths[id] = standardized
        windowSceneKinds[id] = sceneKind
        window.representedURL = URL(fileURLWithPath: standardized)
    }

    func path(for window: NSWindow?) -> String? {
        guard let window else { return nil }
        return windowPaths[ObjectIdentifier(window)]
    }

    func sceneKind(for window: NSWindow?) -> ExplorerWindowSceneKind {
        guard let window else { return .main }
        return windowSceneKinds[ObjectIdentifier(window)] ?? .main
    }

    /// 已注册且当前浏览目录等于 `directoryPath` 的窗口（优先：锚点同组 → 可标签 → key/选中）。
    func windowShowingDirectory(
        _ directoryPath: String,
        preferringGroupOf anchor: NSWindow? = nil
    ) -> NSWindow? {
        let target = ExternalSelectionPathMatcher.standardizedPath(directoryPath)
        let matches = NSApp.windows.filter { window in
            guard !window.isMiniaturized, window.canBecomeKey else { return false }
            let kind = sceneKind(for: window)
            guard kind == .main || kind == .folder else { return false }
            let resolved: String?
            if let registered = path(for: window) {
                resolved = registered
            } else if let urlPath = window.representedURL?.path, !urlPath.isEmpty {
                resolved = urlPath
            } else {
                resolved = nil
            }
            guard let resolved else { return false }
            return ExternalSelectionPathMatcher.standardizedPath(resolved) == target
        }
        if matches.isEmpty {
            let registeredSummary = windowPaths.map { "\($0.value)" }.sorted().joined(separator: ",")
            ExternalOpenDiagnostic.logRaw(
                "windowShowingDirectory miss target=\(target) registered=\(windowPaths.count) paths=[\(registeredSummary)]"
            )
            return nil
        }
        for window in matches where path(for: window) == nil {
            registerWindow(window, path: target, sceneKind: sceneKind(for: window))
        }

        func pickBest(in pool: [NSWindow]) -> NSWindow? {
            guard !pool.isEmpty else { return nil }
            let tabbable = pool.filter { $0.tabbingMode != .disallowed }
            let preferred = tabbable.isEmpty ? pool : tabbable
            if let key = NSApp.keyWindow, preferred.contains(where: { $0 === key }) {
                return key
            }
            if let selected = preferred.first(where: { $0.tabGroup?.selectedWindow === $0 }) {
                return selected
            }
            return preferred.min(by: { $0.orderedIndex < $1.orderedIndex })
        }

        if let anchor {
            let anchorGroup = anchor.tabGroup
            let inGroup = matches.filter { window in
                if let anchorGroup {
                    return window.tabGroup === anchorGroup
                }
                return window === anchor
            }
            if let best = pickBest(in: inGroup) {
                return best
            }
        }

        let multiTab = matches.filter {
            ($0.tabGroup?.windows.count ?? 0) > 1 && $0.tabbingMode != .disallowed
        }
        if let best = pickBest(in: multiTab) {
            return best
        }
        return pickBest(in: matches)
    }

    /// 仅在 `anchor` 所在标签组内查找已显示 `directoryPath` 的窗；无组则只匹配 anchor 自身。
    func windowShowingDirectory(_ directoryPath: String, inTabGroupOf anchor: NSWindow) -> NSWindow? {
        let target = ExternalSelectionPathMatcher.standardizedPath(directoryPath)
        let groupWindows: [NSWindow]
        if let group = anchor.tabGroup {
            groupWindows = Array(group.windows)
        } else {
            groupWindows = [anchor]
        }
        let matches = groupWindows.filter { window in
            guard !window.isMiniaturized, window.canBecomeKey else { return false }
            let kind = sceneKind(for: window)
            guard kind == .main || kind == .folder else { return false }
            let resolved: String?
            if let registered = path(for: window) {
                resolved = registered
            } else if let urlPath = window.representedURL?.path, !urlPath.isEmpty {
                resolved = urlPath
            } else {
                resolved = nil
            }
            guard let resolved else { return false }
            return ExternalSelectionPathMatcher.standardizedPath(resolved) == target
        }
        guard !matches.isEmpty else { return nil }
        if let selected = matches.first(where: { $0.tabGroup?.selectedWindow === $0 }) {
            return selected
        }
        if matches.contains(where: { $0 === anchor }) {
            return anchor
        }
        return matches.min(by: { $0.orderedIndex < $1.orderedIndex })
    }

    /// 同目录窗是否只存在于与锚点不同的标签组 / 独立窗（应改走前台新标签）。
    func isOrphanRelativeToFront(window: NSWindow, anchor: NSWindow?) -> Bool {
        if window.tabbingMode == .disallowed { return true }
        guard let anchor else { return false }
        if window === anchor { return false }
        guard let anchorGroup = anchor.tabGroup else {
            return window.tabGroup != nil
        }
        return window.tabGroup !== anchorGroup
    }

    /// 最近一次 Reveal 合并出的新标签（同目录多开时优先激活它，勿用 path 命中旧标签）。
    func lastMergedRevealTab() -> NSWindow? {
        lastMergedRevealWindow
    }

    /// 距最近一次外部 Reveal 合并完成的秒数；从未合并过则 `nil`。
    func secondsSinceLastExternalRevealMerge() -> TimeInterval? {
        guard let lastExternalRevealMergedAt else { return nil }
        return Date().timeIntervalSince(lastExternalRevealMergedAt)
    }

    /// Reveal 刚落地时，延后判决的 odoc 壳应关掉而不是收成「+」。
    var shouldRejectOrphanAdoptAfterRecentReveal: Bool {
        ExternalRevealPrunePolicy.shouldRejectOrphanAdoptAfterReveal(
            secondsSinceRevealMerge: secondsSinceLastExternalRevealMerge()
        )
    }

    /// 将浏览窗选为当前标签并成为 key（外部 Reveal / 同目录复用）。
    /// - Parameter forceFrontmost: 外部 Reveal 时为 true，用 `orderFrontRegardless` 从微信等发送方抢前台。
    func activateExplorerWindow(_ window: NSWindow, forceFrontmost: Bool = false) {
        // 若曾被拆成独立窗，恢复可标签化以便回到原组选中态。
        if window.tabbingMode == .disallowed {
            window.tabbingMode = .preferred
        }
        configureExplorerWindow(window)
        if let tabGroup = window.tabGroup {
            if tabGroup.selectedWindow !== window {
                tabGroup.selectedWindow = window
            }
            ExplorerTabBarActiveAppearance.scheduleApply()
        }

        let needsForce = forceFrontmost || !NSApp.isActive
        bringExplorerWindowToFront(window, force: needsForce)

        ExternalOpenDiagnostic.logRaw(
            "activateExplorerWindow path=\(path(for: window) ?? "nil") selected=\(window.tabGroup?.selectedWindow === window) key=\(window.isKeyWindow) active=\(NSApp.isActive) force=\(needsForce)"
        )

        // Apple Event 处理同期激活常被发送方（微信）压住；少量延迟再抢前台。
        // 必须合并：外层 deliver 多次 force + 内层多拍，会把主线程打满，微信同步 AE 直接超时（表现为 zip「完全没反应」）。
        if needsForce {
            forceActivateGeneration &+= 1
            let generation = forceActivateGeneration
            forceActivateWindowID = ObjectIdentifier(window)
            for delay in [0.05, 0.25, 0.6] as [TimeInterval] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak window] in
                    guard let window, window.isVisible || window.isMiniaturized else { return }
                    guard generation == self.forceActivateGeneration else { return }
                    guard ObjectIdentifier(window) == self.forceActivateWindowID else { return }
                    if NSApp.isActive,
                       window.isKeyWindow,
                       (window.tabGroup == nil || window.tabGroup?.selectedWindow === window) {
                        return
                    }
                    if window.isMiniaturized {
                        window.deminiaturize(nil)
                    }
                    if let tabGroup = window.tabGroup, tabGroup.selectedWindow !== window {
                        tabGroup.selectedWindow = window
                    }
                    self.bringExplorerWindowToFront(window, force: true)
                    ExternalOpenDiagnostic.logRaw(
                        "activateExplorerWindow retry delay=\(delay) path=\(self.path(for: window) ?? "nil") key=\(window.isKeyWindow) active=\(NSApp.isActive)"
                    )
                }
            }
        } else {
            DispatchQueue.main.async { [weak window] in
                guard let window else { return }
                if let tabGroup = window.tabGroup, tabGroup.selectedWindow !== window {
                    tabGroup.selectedWindow = window
                }
                self.bringExplorerWindowToFront(window, force: false)
            }
        }
    }

    private func bringExplorerWindowToFront(_ window: NSWindow, force: Bool) {
        NSApp.unhide(nil)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

        // 多层激活：微信等发送方在 AE 同期常压住前台，单靠 activate(ignoringOtherApps:) 不够。
        NSApp.activate(ignoringOtherApps: true)
        let opts = NSApplication.ActivationOptions([.activateAllWindows, .activateIgnoringOtherApps])
        _ = NSRunningApplication.current.activate(options: opts)

        if force {
            window.orderFrontRegardless()
        }
        window.makeKeyAndOrderFront(nil)
        if !window.isKeyWindow {
            window.makeKey()
        }
        // 禁止再 NSWorkspace.openApplication(self)：已运行实例上会叠 odoc / 抢 AE，
        // 微信同步等待 Reveal 时极易超时，表现为「点了完全没反应」。
    }

    /// odoc 叠出的无 path 浏览主窗：仅在外部 open 抑制期内、且确认为浏览窗时才杀。
    /// 注意：不可在全局 `orderFront` 里对任意 path=nil 窗下手——会误杀菜单/面板，导致菜单栏点不开。
    func shouldKillSurplusOdocWindow(_ window: NSWindow) -> Bool {
        // 合并 / 选中标签进行中绝不能关窗，否则 NSWindowStackController 会 SIGABRT。
        if isMergingNewTab || isRevealingMergedTab { return false }
        // 仅保护「外部 Reveal」pending；用户「+」pending 不能挡住杀 odoc 壳。
        if pendingNewTab?.isExternalReveal == true { return false }
        if isProgrammaticTabGenerationActive {
            if pendingNewTab?.isExternalReveal == true { return false }
            // 世代内已放行的新标签（path 可能尚未 register）不可杀。
            if let generation = programmaticTabGeneration,
               generation.allowedNewWindowIDs.contains(ObjectIdentifier(window)) {
                return false
            }
        }
        if path(for: window) != nil { return false }
        // 单窗口模式正在向该窗投递 pending 时绝不可杀（即便尚未 register path）。
        if ExternalFolderOpenCenter.shared.isPendingDeliveryWindow(window) {
            return false
        }

        // 只在外部 Reveal/odoc 抑制窗内动手；平时绝不动。
        guard let until = suppressSurplusRestoredWindowsUntil, Date() < until else {
            return false
        }
        // 抑制期内若仍残留「+」pending：先清掉，再杀壳（避免 merge 成空标签）。
        if pendingNewTab != nil, pendingNewTab?.isExternalReveal != true {
            clearStaleNonRevealPendingNewTab(reason: "kill-odoc-over-plus-pending")
        }
        guard hasRegisteredWindows || ExternalFolderOpenCenter.shared.isSessionEstablished else {
            return false
        }

        // 排除菜单、面板、非普通层级窗。
        if window is NSPanel { return false }
        if window.level != .normal { return false }
        if window.styleMask.contains(.nonactivatingPanel) { return false }
        if !window.styleMask.contains(.titled) { return false }
        if !window.canBecomeKey { return false }

        // 未登记的 sceneKind 默认 .main，不可单独依赖；要求已是 tab 候选或挂在浏览 tabGroup。
        if window.tabbingMode == .disallowed { return false }
        if let group = window.tabGroup,
           group.windows.contains(where: { path(for: $0) != nil }) {
            return true
        }
        // 独立冒出的 titled 主窗（尚无 tabGroup）在抑制期内也可关。
        return window.tabGroup == nil
    }

    /// 关掉多余窗前先切走选中标签，减少「闪一下再关」的观感。
    func closeSurplusWindow(_ window: NSWindow, reason: String) {
        // 外部打开正在投递的目标窗绝不可关，否则 ContentView 半途销毁 → 跳转失败 / SIGABRT。
        if ExternalFolderOpenCenter.shared.isPendingDeliveryWindow(window) {
            ExternalOpenDiagnostic.logRaw(
                "close surplus skipped — pending delivery target reason=\(reason)"
            )
            return
        }
        // 合并中延后关窗，避免和 setSelectedWindow / addTabbedWindow 打架导致崩溃。
        if isMergingNewTab || isRevealingMergedTab {
            ExternalOpenDiagnostic.logRaw(
                "close surplus deferred reason=\(reason) path=\(path(for: window) ?? "nil")"
            )
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.closeSurplusWindow(window, reason: "\(reason)-deferred")
            }
            return
        }
        ExternalOpenDiagnostic.logRaw(
            "close surplus window reason=\(reason) path=\(path(for: window) ?? "nil")"
        )
        // 保住本应用前台，但不要 makeKeyAndOrderFront 其它浏览标签：
        // 微信/odoc 壳关闭时若抢 key，会把正在合并的 Reveal 新标签挤掉。
        NSApp.activate(ignoringOtherApps: true)
        if let group = window.tabGroup {
            let others = group.windows.filter { $0 !== window }
            let preferred = others.first { path(for: $0) != nil } ?? others.first
            if let preferred, group.selectedWindow === window {
                group.selectedWindow = preferred
            }
        }
        // 禁止再并进标签栏。
        window.tabbingMode = .disallowed
        window.alphaValue = 0
        window.orderOut(nil)
        DispatchQueue.main.async {
            window.close()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// 主场景标签合并后，供新 `ContentView` 同步目录与外部选中项。
    func consumeInitialNavigationForNewTab(in window: NSWindow) -> PendingMainTabNavigation? {
        pendingMainTabNavigations.removeValue(forKey: ObjectIdentifier(window))
    }

    /// 新建标签的窗口尚未挂载时，预读待导航目标，避免先加载首页再跳转。
    func peekPendingNewTabNavigation() -> PendingMainTabNavigation? {
        guard let pending = pendingNewTab else { return nil }
        return PendingMainTabNavigation(
            path: pending.path,
            selectionPath: pending.selectionPath,
            itemsSnapshot: pending.itemsSnapshot
        )
    }

    /// 当前 pending 是否来自外部 Reveal（nil = 无 pending）。
    var pendingNewTabIsExternalReveal: Bool? {
        pendingNewTab.map(\.isExternalReveal)
    }

    /// 仅当 pending 属于用户「+」且未处在外部抑制时，才应保留系统壳。
    var shouldRetainSystemNewTabShell: Bool {
        guard let pending = pendingNewTab, !pending.isExternalReveal else { return false }
        return !isExternalOpenSuppressionActive
    }

    var hasRegisteredWindows: Bool {
        !windowPaths.isEmpty
    }

    /// 当前可见的浏览窗（含尚未 register path 的壳）。
    var hasVisibleBrowserWindows: Bool {
        !visibleBrowserWindows().isEmpty
    }

    func visibleBrowserWindows() -> [NSWindow] {
        NSApp.windows.filter { window in
            guard window.isVisible || window.isMiniaturized else { return false }
            guard window.canBecomeKey else { return false }
            let kind = sceneKind(for: window)
            if kind == .main || kind == .folder { return true }
            if path(for: window) != nil { return true }
            // 尚未 register、但已挂在含已登记窗的 tabGroup 里的壳。
            if let group = window.tabGroup,
               group.windows.contains(where: { path(for: $0) != nil }) {
                return true
            }
            return false
        }
    }

    /// 外部文档/Reveal 到达前后调用：后续多余 restored 主窗一律关闭。
    func beginExternalDocumentOpenSuppression(duration: TimeInterval = 2.5) {
        let until = Date().addingTimeInterval(duration)
        suppressSurplusRestoredWindowsUntil = until
        // 注意：不要写 ignoreSystemNewWindowForTabUntil。
        // 否则 Reveal 后 2.5s 内标签栏「+」会被 systemNewTabAction 直接吞掉，表现为「zip 好了但加号坏了」。
        // ignore 只用于挡住程序化开标签时系统叠出来的重复壳。
        // 清掉用户「+」误写的 pending，否则 odoc 壳会被 merge 成空标签，微信 Reveal 失效。
        clearStaleNonRevealPendingNewTab(reason: "external-open-suppression")
        ExternalOpenDiagnostic.logRaw("external-open suppression begin duration=\(duration)")
    }

    /// 取消系统「+」超时 bridge，并清掉非 Reveal 的 pending（世代一并结束）。
    func clearStaleNonRevealPendingNewTab(reason: String) {
        systemPlusBridgeFallbackWorkItem?.cancel()
        systemPlusBridgeFallbackWorkItem = nil
        pendingNewTabSafetyWorkItem?.cancel()
        pendingNewTabSafetyWorkItem = nil
        guard let pending = pendingNewTab, !pending.isExternalReveal else { return }
        ExternalOpenDiagnostic.logRaw(
            "clear stale + pending reason=\(reason) path=\(pending.path)"
        )
        pendingNewTab = nil
        endProgrammaticTabGeneration()
    }

    /// pending 若长时间未被窗消费，自动清掉，避免「+」永久 swallow。
    private func schedulePendingNewTabSafetyTimeout(isExternalReveal: Bool) {
        pendingNewTabSafetyWorkItem?.cancel()
        let expectedReveal = isExternalReveal
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingNewTabSafetyWorkItem = nil
            guard let pending = self.pendingNewTab,
                  pending.isExternalReveal == expectedReveal else { return }
            ExternalOpenDiagnostic.logRaw(
                "pending new-tab safety timeout clear reveal=\(expectedReveal) path=\(pending.path)"
            )
            self.pendingNewTab = nil
            self.endProgrammaticTabGeneration()
        }
        pendingNewTabSafetyWorkItem = work
        let delay: TimeInterval = isExternalReveal ? 4.0 : 2.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 已有浏览会话时，无参 main 的 restored 启动是 odoc 叠出来的第二窗，应关闭。
    func shouldRejectSurplusRestoredMainWindow() -> Bool {
        // 合法新标签走 initialPath / peekPendingNewTabNavigation，不会进 restored 分支。
        // 世代内出现的无参 restored 一律拒。
        if isProgrammaticTabGenerationActive { return true }
        // 只有「已经登记过其它浏览窗」时才拒。
        // 禁止用 hasVisibleBrowserWindows：未 register 的窗 sceneKind 默认 .main，
        // 冷启动会把自己判成已有浏览窗 → rejected-restored → close → 崩溃/闪退。
        // 禁止单靠 isSessionEstablished：ContentView 重建时窗仍在 registry，会自杀。
        return hasRegisteredWindows
    }

    /// hostWindow 挂上后二次确认：已登记的窗是 SwiftUI 重建，不是 surplus。
    func shouldCloseAsSurplusRestoredWindow(_ window: NSWindow) -> Bool {
        if path(for: window) != nil { return false }
        if windowSceneKinds[ObjectIdentifier(window)] != nil { return false }
        if isProgrammaticTabGenerationActive {
            // 世代内允许的新窗由 noteWindowAppeared / initialPath 放行；无 path 的壳可关。
            return true
        }
        // 还没有任何已登记窗时，这就是首个主窗，不能关。
        return hasRegisteredWindows
    }

    /// 调试：清空遗留 ⌘N pending，避免下一扇窗被 detach 成独立窗。
    func clearStalePendingOpen(reason: String) {
        guard pendingOpen != nil else { return }
        ExternalOpenDiagnostic.logRaw("clear stale pendingOpen reason=\(reason)")
        pendingOpen = nil
    }

    /// 程序化新建标签进行中，或刚结束后的短抑制窗：系统 `newWindowForTab` 应只关壳、勿再开一页。
    var shouldIgnoreSystemNewWindowForTab: Bool {
        if pendingNewTab != nil { return true }
        if isProgrammaticTabGenerationActive { return true }
        if let until = ignoreSystemNewWindowForTabUntil, Date() < until {
            return true
        }
        if let until = suppressSurplusRestoredWindowsUntil, Date() < until {
            return true
        }
        return false
    }

    var isProgrammaticTabGenerationActive: Bool {
        guard let generation = programmaticTabGeneration else { return false }
        return Date() < generation.expiresAt
    }

    /// 世代内出现的窗：路径命中 target / 仍有 pending 的首个新窗放行，其余关闭。
    /// - Returns: `true` 表示本窗应继续；`false` 表示已安排关闭。
    @discardableResult
    func noteWindowAppearedDuringProgrammaticTabGeneration(
        _ window: NSWindow,
        path: String? = nil
    ) -> Bool {
        guard var generation = programmaticTabGeneration, Date() < generation.expiresAt else {
            return true
        }
        let id = ObjectIdentifier(window)
        if generation.preexistingWindowIDs.contains(id) {
            return true
        }
        if generation.allowedNewWindowIDs.contains(id) {
            return true
        }

        let standardizedPath = path.map { ExternalSelectionPathMatcher.standardizedPath($0) }
        let matchesTarget = standardizedPath == generation.targetPath
        let pendingStillOpen = pendingNewTab != nil

        // 只允许「恰好一个」新窗：已有 allowed 后，即便路径命中 target 也关掉（防止 SwiftUI 双开 folder）。
        if !generation.allowedNewWindowIDs.isEmpty {
            ExternalOpenDiagnostic.logRaw(
                "tab-generation close surplus-allowed window=\(id) path=\(standardizedPath ?? "nil") target=\(generation.targetPath)"
            )
            DispatchQueue.main.async {
                window.close()
            }
            return false
        }

        if matchesTarget || pendingStillOpen {
            generation.allowedNewWindowIDs.insert(id)
            programmaticTabGeneration = generation
            ExternalOpenDiagnostic.logRaw(
                "tab-generation allow window=\(id) path=\(standardizedPath ?? "nil") target=\(generation.targetPath)"
            )
            return true
        }

        ExternalOpenDiagnostic.logRaw(
            "tab-generation close spurious window=\(id) path=\(standardizedPath ?? "nil") target=\(generation.targetPath)"
        )
        DispatchQueue.main.async {
            window.close()
        }
        return false
    }

    /// 无 pending / initialPath 的 bootstrap 若落在世代内，禁止 `restoredLaunchPath`（会造 Desktop 第三标签）。
    func shouldRejectRestoredLaunchBootstrap() -> Bool {
        isProgrammaticTabGenerationActive
    }

    func beginProgrammaticTabGeneration(from anchor: NSWindow, targetPath: String, duration: TimeInterval = 2.0) {
        // 只把「锚点」标为 preexisting。tabGroup 里未登记 / path==nil 的壳不能保护，
        // 否则 odoc 叠出来的第二窗会永远活着。
        var preexisting: Set<ObjectIdentifier> = [ObjectIdentifier(anchor)]
        if let group = anchor.tabGroup {
            for window in group.windows {
                let id = ObjectIdentifier(window)
                if id == ObjectIdentifier(anchor) { continue }
                if let registered = path(for: window), !registered.isEmpty {
                    preexisting.insert(id)
                } else {
                    // 不要同步 close：会弄坏正在用的 NSWindowStackController，随后 merge 必崩。
                    // 留给 merge 后的 prune / 异步 odoc 清理。
                    ExternalOpenDiagnostic.logRaw(
                        "tab-generation skip sync-close nil-shell before begin"
                    )
                }
            }
        }
        let expires = Date().addingTimeInterval(duration)
        programmaticTabGeneration = ProgrammaticTabGeneration(
            id: UUID(),
            anchor: anchor,
            targetPath: ExternalSelectionPathMatcher.standardizedPath(targetPath),
            preexistingWindowIDs: preexisting,
            allowedNewWindowIDs: [],
            expiresAt: expires
        )
        ignoreSystemNewWindowForTabUntil = expires
        let pathList = (anchor.tabGroup?.windows ?? [anchor]).map { path(for: $0) ?? "nil" }.joined(separator: ", ")
        ExternalOpenDiagnostic.logRaw(
            "tab-generation begin target=\(targetPath) preexisting=\(preexisting.count) paths=[\(pathList)]"
        )
    }

    func extendProgrammaticTabGeneration(by duration: TimeInterval = 1.5) {
        guard var generation = programmaticTabGeneration else { return }
        generation.expiresAt = Date().addingTimeInterval(duration)
        programmaticTabGeneration = generation
        ignoreSystemNewWindowForTabUntil = generation.expiresAt
    }

    func endProgrammaticTabGeneration() {
        programmaticTabGeneration = nil
        ExternalOpenDiagnostic.logRaw("tab-generation end")
    }

    /// 世代内创建、且不是唯一合法新标签的窗（供 coalesce 兜底）。
    func spuriousWindowsCreatedDuringProgrammaticTabGeneration() -> [NSWindow] {
        guard let generation = programmaticTabGeneration, Date() < generation.expiresAt else {
            return []
        }
        return NSApp.windows.filter { window in
            let id = ObjectIdentifier(window)
            guard !generation.preexistingWindowIDs.contains(id) else { return false }
            guard window.tabbingMode != .disallowed else { return false }
            let kind = sceneKind(for: window)
            guard kind == .main || kind == .folder else { return false }
            return !generation.allowedNewWindowIDs.contains(id)
        }
    }

    /// Reveal 合并后：关掉世代外冒出的窗，以及与锚点同路径的多余复本（untitled→Desktop）。
    func pruneDuplicateAnchorTabsForReveal(anchor: NSWindow, newTab: NSWindow) {
        pruneTabGroupAfterExternalReveal(anchor: anchor, newTab: newTab)
        let front = (newTab.tabGroup === anchor.tabGroup || newTab.tabGroup == nil)
            ? newTab
            : (lastMergedRevealWindow ?? newTab)
        activateExplorerWindow(front)
    }

    private func pruneTabGroupAfterExternalReveal(anchor: NSWindow, newTab: NSWindow) {
        // 新标签若没并进锚点组，先重试合并；失败也绝不能以「新组」为 keeper 去清掉旧组。
        ensureRevealTabJoinedAnchorGroup(newTab: newTab, anchor: anchor)

        let anchorGroup = anchor.tabGroup
        let keeperGroup = anchorGroup ?? newTab.tabGroup
        let generation = programmaticTabGeneration
        let targetPath = generation?.targetPath
            ?? path(for: newTab)
            ?? path(for: anchor)
        let anchorID = ObjectIdentifier(anchor)
        let newID = ObjectIdentifier(newTab)

        if let keeperGroup {
            for window in Array(keeperGroup.windows) {
                let id = ObjectIdentifier(window)
                let action = ExternalRevealPrunePolicy.sameGroupAction(
                    windowPath: path(for: window),
                    targetPath: targetPath,
                    isAnchor: id == anchorID,
                    isNewTab: id == newID,
                    isPreexisting: generation?.preexistingWindowIDs.contains(id) == true,
                    isGenerationAllowed: generation?.allowedNewWindowIDs.contains(id) == true
                )
                if case .close(let reason) = action {
                    ExternalOpenDiagnostic.logRaw(
                        "tab-generation prune \(reason) path=\(path(for: window) ?? "nil")"
                    )
                    closeSurplusWindow(window, reason: "prune-after-reveal")
                }
            }
        }

        // 其它组：只关 nil 壳与目标目录游离复本；已登记的其它目录标签一律保留。
        for window in NSApp.windows {
            guard window.canBecomeKey else { continue }
            let kind = sceneKind(for: window)
            guard kind == .main || kind == .folder || windowPaths[ObjectIdentifier(window)] != nil else {
                continue
            }
            let inAnchorGroup = (anchorGroup != nil && window.tabGroup === anchorGroup)
            let action = ExternalRevealPrunePolicy.detachedWindowAction(
                windowPath: path(for: window),
                targetPath: targetPath,
                isInAnchorGroup: inAnchorGroup,
                isAnchor: window === anchor,
                isNewTab: window === newTab
            )
            if case .close(let reason) = action {
                ExternalOpenDiagnostic.logRaw(
                    "tab-generation prune \(reason) path=\(path(for: window) ?? "nil")"
                )
                closeSurplusWindow(window, reason: "prune-after-reveal")
            }
        }
    }

    /// 外部 Reveal 新标签必须留在锚点标签组；独立成组后 prune 会误伤旧窗。
    private func ensureRevealTabJoinedAnchorGroup(newTab: NSWindow, anchor: NSWindow) {
        guard newTab !== anchor else { return }
        if let anchorGroup = anchor.tabGroup, newTab.tabGroup === anchorGroup {
            return
        }
        ExternalOpenDiagnostic.logRaw(
            "reveal rejoin tab group new=\(path(for: newTab) ?? "nil") anchor=\(path(for: anchor) ?? "nil")"
        )
        newTab.tabbingMode = .preferred
        anchor.tabbingMode = .preferred
        anchor.addTabbedWindow(newTab, ordered: .above)
        if newTab.tabGroup !== anchor.tabGroup {
            ExternalOpenDiagnostic.logRaw(
                "reveal rejoin failed — keep both groups; skip destructive prune of anchor group"
            )
        }
    }

    private func beginIgnoreSystemNewWindowForTab(for duration: TimeInterval = 1.0) {
        ignoreSystemNewWindowForTabUntil = Date().addingTimeInterval(duration)
    }

    /// 标签栏「+」与 ⌘T / 工具栏同路径：直接 `openNewTab`，不依赖系统壳 + bridge。
    /// - Returns: `true` 已处理（含外部抑制时的吞掉）；`false` 交给系统原实现。
    @discardableResult
    func handleTabBarPlusLikeCommandT(from window: NSWindow?, sender: Any?) -> Bool {
        // swizzle 与 AppDelegate 可能各调一次：第二次只丢壳，勿再开标签。
        if let pending = pendingNewTab, !pending.isExternalReveal, isProgrammaticTabGenerationActive {
            if let shell = sender as? NSWindow, path(for: shell) == nil {
                closeSurplusWindow(shell, reason: "tab-bar-plus-dup-shell")
            }
            ExternalOpenDiagnostic.logRaw("tab-bar + ignore dup — openNewTab already in flight")
            return true
        }

        if shouldSwallowTabBarPlusForExternalOpen {
            ExternalOpenDiagnostic.logRaw("tab-bar + swallow — external open / reveal AE")
            if let shell = sender as? NSWindow, path(for: shell) == nil {
                closeSurplusWindow(shell, reason: "tab-bar-plus-external-swallow")
            }
            return true
        }

        // 悬挂的用户「+」pending 会挡住 openNewTab；世代已结束时清掉再开。
        if pendingNewTab != nil,
           pendingNewTab?.isExternalReveal != true,
           !isProgrammaticTabGenerationActive {
            clearStaleNonRevealPendingNewTab(reason: "tab-bar-plus-stale-pending")
        }

        let host = window
            ?? (sender as? NSWindow)
            ?? NSApp.keyWindow
        let anchor = preferredNewTabAnchor(excluding: nil)
            ?? host.flatMap { path(for: $0) != nil ? $0 : nil }
            ?? host?.tabGroup?.windows.first(where: { path(for: $0) != nil })
            ?? NSApp.keyWindow.flatMap { path(for: $0) != nil ? $0 : nil }

        guard let anchor, let tabPath = path(for: anchor), !tabPath.isEmpty else {
            ExternalOpenDiagnostic.logRaw("tab-bar + passThrough — no registered anchor path")
            return false
        }

        // 系统预建壳不要用：⌘T 也不用壳，关掉以免空标签残留。
        if let shell = sender as? NSWindow, path(for: shell) == nil {
            closeSurplusWindow(shell, reason: "tab-bar-plus-discard-shell")
        }
        if let host, path(for: host) == nil, host !== anchor {
            closeSurplusWindow(host, reason: "tab-bar-plus-discard-host-shell")
        }

        ExternalOpenDiagnostic.logRaw("tab-bar + → openNewTab (⌘T path) path=\(tabPath)")
        openNewTab(path: tabPath, from: anchor)
        return true
    }

    /// 仅在「正在投递外部 Reveal/odoc」时吞「+」；抑制倒计时本身不挡（否则 Reveal 后加号失灵，⌘T 却正常）。
    private var shouldSwallowTabBarPlusForExternalOpen: Bool {
        if pendingNewTab?.isExternalReveal == true { return true }
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        if ExternalOpenIntentDetector.isRevealAppleEvent(event) {
            return true
        }
        let id = event.eventID
        return id == AEEventID(kAEOpenDocuments) || id == AEEventID(kAERevealSelection)
    }

    /// 系统标签栏「+」/ `newWindowForTab:`：只准备 pending，由系统原建窗路径创建唯一一扇窗。
    /// 切勿再 `openMainWindow`，否则会与系统壳叠成「成功一次 + 立刻 rejected 闪 Finder」。
    /// - Note: 热路径已改走 `handleTabBarPlusLikeCommandT`（与 ⌘T 一致）；保留本方法供旧逻辑对照。
    func systemNewTabAction(from window: NSWindow?) -> SystemNewTabAction {
        let anchor = preferredNewTabAnchor(excluding: window)
            ?? window.flatMap { candidate in
                path(for: candidate) != nil ? candidate : nil
            }
            ?? window?.tabGroup?.windows.first(where: { path(for: $0) != nil })
        guard let anchor, let tabPath = path(for: anchor), !tabPath.isEmpty else {
            return .passThrough
        }

        if pendingNewTab != nil || isProgrammaticTabGenerationActive {
            ExternalOpenDiagnostic.logRaw("system + swallow — pending/generation in flight")
            return .swallow
        }
        // 仅在外部 Reveal/odoc 抑制期内吞「+」，避免假 pending 抢走微信壳。
        // 不再看 ignoreSystemNewWindowForTabUntil：那是防叠壳用的，会误伤用户点加号。
        if let until = suppressSurplusRestoredWindowsUntil, Date() < until {
            ExternalOpenDiagnostic.logRaw("system + swallow — external-open suppression")
            return .swallow
        }
        // 微信/odoc 投递期间可能先触发 newWindowForTab；勿写成假「+」pending。
        if NSAppleEventManager.shared().currentAppleEvent != nil {
            ExternalOpenDiagnostic.logRaw("system + swallow — Apple Event in flight")
            return .swallow
        }

        beginIgnoreSystemNewWindowForTab(for: 0.35)
        beginProgrammaticTabGeneration(from: anchor, targetPath: tabPath, duration: 0.7)
        pendingNewTab = PendingNewTab(
            sourceWindow: anchor,
            sceneKind: sceneKind(for: anchor),
            path: tabPath,
            selectionPath: nil,
            itemsSnapshot: nil,
            activatesTab: true,
            isExternalReveal: false
        )
        ExternalOpenDiagnostic.logRaw("system + prepare pending path=\(tabPath)")
        schedulePendingNewTabSafetyTimeout(isExternalReveal: false)
        return .createWithOriginal
    }

    /// 系统「+」已写入 pending 后：若短时内没有窗来消费，再 bridge 建唯一一扇窗。
    func scheduleSystemPlusBridgeFallbackIfNeeded() {
        systemPlusBridgeFallbackWorkItem?.cancel()
        guard let pending = pendingNewTab, !pending.isExternalReveal else { return }
        let expectedPath = pending.path
        let anchor = pending.sourceWindow
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.systemPlusBridgeFallbackWorkItem = nil
            guard let current = self.pendingNewTab,
                  !current.isExternalReveal,
                  current.path == expectedPath,
                  current.sourceWindow === anchor else { return }
            // 抑制期内若仍是用户「+」pending：照样 bridge，否则 pending 悬挂导致之后加号全吞。
            if self.isExternalOpenSuppressionActive {
                ExternalOpenDiagnostic.logRaw(
                    "system + fallback bridge during suppression path=\(expectedPath)"
                )
            }
            ExternalOpenDiagnostic.logRaw(
                "system + fallback bridge after timeout path=\(expectedPath)"
            )
            self.openBridgeWindowForPendingNewTabIfNeeded()
        }
        systemPlusBridgeFallbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    /// 兼容旧调用点：与 ⌘T 同路径打开新标签。
    @discardableResult
    func handleSystemNewWindowForTab(from window: NSWindow?) -> Bool {
        handleTabBarPlusLikeCommandT(from: window, sender: nil)
    }

    var hasPendingNewTab: Bool { pendingNewTab != nil }

    func openBridgeWindowForPendingNewTabIfNeeded() {
        guard let pending = pendingNewTab else { return }
        switch pending.sceneKind {
        case .main:
            ExternalOpenDiagnostic.logRaw("system + fallback openMainWindow path=\(pending.path)")
            ExplorerWindowOpenBridge.shared.openMainWindow?()
        case .folder:
            ExplorerWindowOpenBridge.shared.openFolderWindow?(
                ExplorerFolderWindowValue(path: pending.path, selectionPath: pending.selectionPath)
            )
        }
    }

    /// 外部 odoc/Reveal 抑制是否仍在有效期内（供延后判决孤儿窗）。
    var isExternalOpenSuppressionActive: Bool {
        if let until = suppressSurplusRestoredWindowsUntil, Date() < until {
            return true
        }
        return false
    }

    /// 系统「+」未走 `newWindowForTab`、直接抛出无参 main 壳时：收养为新标签（避免 rejected-restored 闪关）。
    /// 注意：odoc 壳常比 `application(open:)` 更早到达，禁止在抑制生效前立刻调用本方法。
    func beginAdoptingOrphanMainWindowAsNewTab() -> PendingMainTabNavigation? {
        // 已有程序化 pending 时留给那一扇窗，勿让壳窗抢走。
        if pendingNewTab != nil { return nil }
        if isProgrammaticTabGenerationActive { return nil }
        // 抑制期：仅当仍可能是 odoc 竞态时拒绝。Reveal 合并后已缩短抑制，用户「+」应可收养。
        if isExternalOpenSuppressionActive {
            ExternalOpenDiagnostic.logRaw("adopt orphan skipped — external suppression active")
            return nil
        }
        // Reveal 刚合并完：迟到的 odoc 壳绝不能收成同目录「+」，否则会二次 merge 并 prune 掉真 Reveal 标签。
        if shouldRejectOrphanAdoptAfterRecentReveal {
            ExternalOpenDiagnostic.logRaw("adopt orphan skipped — recent external reveal merge")
            return nil
        }
        // 当前 Apple Event 是 Reveal/打开文档时，绝不能把 odoc 壳收成「+」。
        if let event = NSAppleEventManager.shared().currentAppleEvent {
            let id = event.eventID
            if ExternalOpenIntentDetector.isRevealAppleEvent(event)
                || id == AEEventID(kAEOpenDocuments)
                || id == AEEventID(kAERevealSelection) {
                ExternalOpenDiagnostic.logRaw("adopt orphan skipped — Reveal/odoc Apple Event")
                return nil
            }
        }
        // 不再因 ignoreSystemNewWindowForTabUntil 拒绝收养：
        // Reveal/⌘T 后的 ignore 窗会让 folder 场景系统「+」壳无法变成标签。
        guard hasRegisteredWindows else { return nil }
        guard let anchor = preferredNewTabAnchor() else { return nil }
        guard let tabPath = path(for: anchor), !tabPath.isEmpty else { return nil }

        beginIgnoreSystemNewWindowForTab(for: 0.35)
        beginProgrammaticTabGeneration(from: anchor, targetPath: tabPath, duration: 0.7)
        pendingNewTab = PendingNewTab(
            sourceWindow: anchor,
            sceneKind: sceneKind(for: anchor),
            path: tabPath,
            selectionPath: nil,
            itemsSnapshot: nil,
            activatesTab: true,
            isExternalReveal: false
        )
        ExternalOpenDiagnostic.logRaw(
            "adopt orphan main as new tab path=\(tabPath)"
        )
        return peekPendingNewTabNavigation()
    }

    /// 选新标签锚点：有登记 path 的浏览窗，优先当前选中标签 / 可见 key / 最前。
    func preferredNewTabAnchor(excluding excluded: NSWindow? = nil) -> NSWindow? {
        let candidates = NSApp.windows.filter { window in
            if let excluded, window === excluded { return false }
            guard path(for: window) != nil else { return false }
            guard window.tabbingMode != .disallowed else { return false }
            guard window.isVisible || window.isMiniaturized else { return false }
            let kind = sceneKind(for: window)
            return kind == .main || kind == .folder
        }
        if let selected = candidates.first(where: {
            $0.isVisible && $0.tabGroup?.selectedWindow === $0
        }) {
            return selected
        }
        if let key = candidates.first(where: \.isKeyWindow) {
            return key
        }
        return candidates.min(by: { $0.orderedIndex < $1.orderedIndex })
    }

    /// 外部 Reveal：用 folder WindowValue 带 path+selection 开窗，再合并进锚点标签组。
    /// 同目录也允许再开一页（每次 Reveal = 新标签 + 选中）。
    func openExternalRevealTab(
        path: String,
        selectionPath: String?,
        from sourceWindow: NSWindow?,
        activatesTab: Bool = true
    ) {
        let anchor = sourceWindow ?? NSApp.keyWindow
        guard let anchor else {
            ExternalOpenDiagnostic.logRaw("openExternalRevealTab failed — no anchor")
            return
        }

        ExternalOpenDiagnostic.logRaw(
            "openExternalRevealTab begin path=\(path) selection=\(selectionPath ?? "nil") anchor=\(self.path(for: anchor) ?? "nil")"
        )

        // 系统「+」误收养 odoc 壳时会占住 pending；Reveal 必须能清掉非 Reveal 的陈旧 pending。
        if let pending = pendingNewTab {
            if pending.isExternalReveal {
                ExternalOpenDiagnostic.logRaw(
                    "openExternalRevealTab ignored — reveal pending already in flight path=\(pending.path)"
                )
                return
            }
            ExternalOpenDiagnostic.logRaw(
                "openExternalRevealTab clear stale non-reveal pending path=\(pending.path)"
            )
            clearStaleNonRevealPendingNewTab(reason: "openExternalRevealTab")
        }

        beginExternalDocumentOpenSuppression(duration: 1.2)
        beginProgrammaticTabGeneration(from: anchor, targetPath: path, duration: 1.0)

        configureExplorerWindow(anchor)

        // 关键：清掉遗留的 ⌘N pendingOpen，否则 handleExplorerWindowDidAppear
        // 会把 Reveal 新标签 removeWindow + tabbingMode=.disallowed 拆成独立窗。
        if pendingOpen != nil {
            ExternalOpenDiagnostic.logRaw("openExternalRevealTab clear stale pendingOpen(.newWindow)")
            pendingOpen = nil
        }

        pendingNewTab = PendingNewTab(
            sourceWindow: anchor,
            sceneKind: sceneKind(for: anchor),
            path: path,
            selectionPath: selectionPath,
            itemsSnapshot: nil,
            activatesTab: activatesTab,
            isExternalReveal: true
        )
        schedulePendingNewTabSafetyTimeout(isExternalReveal: true)

        guard let openFolderWindow = ExplorerWindowOpenBridge.shared.openFolderWindow else {
            ExternalOpenDiagnostic.logRaw("openExternalRevealTab failed — no openFolderWindow bridge")
            pendingNewTab = nil
            endProgrammaticTabGeneration()
            return
        }

        ExternalOpenDiagnostic.logRaw(
            "openExternalRevealTab folder-value path=\(path) selection=\(selectionPath ?? "nil")"
        )
        openFolderWindow(
            ExplorerFolderWindowValue(path: path, selectionPath: selectionPath)
        )
    }

    /// 在当前窗口组中新建标签页（工具栏 / ⌘T / 系统标签栏「+」：同场景、同路径、直接合并）。
    /// - Parameter activatesTab: 外部 Reveal 等场景为 true，合并后强制选中并激活新标签。
    func openNewTab(
        path: String,
        selectionPath: String? = nil,
        itemsSnapshot: [FileItem]? = nil,
        from sourceWindow: NSWindow?,
        activatesTab: Bool = true
    ) {
        let anchor = sourceWindow ?? NSApp.keyWindow
        guard let anchor else { return }

        configureExplorerWindow(anchor)

        let sceneKind = sceneKind(for: anchor)
        // 已有进行中的新建：绝不能覆盖 pending（否则会丢掉 selectionPath）或再开第二窗。
        if pendingNewTab != nil {
            ExternalOpenDiagnostic.logRaw(
                "openNewTab ignored — pending already in flight path=\(pendingNewTab?.path ?? "?")"
            )
            return
        }

        beginIgnoreSystemNewWindowForTab(for: 0.35)
        // 工具栏 ⌘T 也开世代，防止系统壳叠页；时长保持短，避免隔次点「+」被吞。
        beginProgrammaticTabGeneration(from: anchor, targetPath: path, duration: 0.7)

        pendingNewTab = PendingNewTab(
            sourceWindow: anchor,
            sceneKind: sceneKind,
            path: path,
            selectionPath: selectionPath,
            itemsSnapshot: itemsSnapshot,
            activatesTab: activatesTab,
            isExternalReveal: false
        )
        schedulePendingNewTabSafetyTimeout(isExternalReveal: false)

        switch sceneKind {
        case .main:
            ExternalOpenDiagnostic.logRaw("openNewTab openMainWindow path=\(path)")
            ExplorerWindowOpenBridge.shared.openMainWindow?()
        case .folder:
            guard let openFolderWindow = ExplorerWindowOpenBridge.shared.openFolderWindow else {
                pendingNewTab = nil
                endProgrammaticTabGeneration()
                return
            }
            ExternalOpenDiagnostic.logRaw("openNewTab openFolderWindow path=\(path)")
            openFolderWindow(
                ExplorerFolderWindowValue(path: path, selectionPath: selectionPath)
            )
        }
    }

    /// 窗口即将 orderFront 时拦截：把 pending 新标签直接合并进锚点窗，避免独立窗闪现。
    /// - Returns: 已处理则返回 `true`，调用方勿再走普通置前。
    @discardableResult
    func interceptOrderFrontIfPendingNewTab(_ window: NSWindow) -> Bool {
        // 合并中的 setSelectedWindow → makeKeyAndOrderFront 绝不能再进 merge。
        if isMergingNewTab || isRevealingMergedTab { return false }

        let windowID = ObjectIdentifier(window)
        if suppressOrderFrontWindowIDs.remove(windowID) != nil {
            // 后台合并的新标签：忽略系统多余置前，避免抢选中态造成闪动。
            return true
        }

        // 注意：不要在全局 orderFront 里 close 窗。菜单/面板也会走 makeKeyAndOrderFront，
        // 误杀会导致菜单栏完全点不开。odoc 壳只在 attemptTabMerge / rejected-restored 里关。

        guard let pending = pendingNewTab else { return false }
        guard pending.sourceWindow !== window else { return false }
        // 即便系统先把新窗标成 .disallowed，也要合并；merge 内会改回 .preferred。
        _ = noteWindowAppearedDuringProgrammaticTabGeneration(window, path: pending.path)
        mergeNewTabWindow(window, into: pending.sourceWindow, pending: pending)
        return true
    }

    /// 在 `NSWindow` 挂到视图层级时尽早合并，避免独立窗口闪现。
    /// - Returns: `false` 表示本窗已作为 surplus 关闭，调用方勿再 configure/merge。
    @discardableResult
    func attemptTabMerge(for window: NSWindow) -> Bool {
        if shouldKillSurplusOdocWindow(window) {
            // 异步关：同步关会撞上并行的 mergeNewTabWindow/setSelectedWindow → SIGABRT。
            let victim = window
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard self.shouldKillSurplusOdocWindow(victim) else { return }
                self.closeSurplusWindow(victim, reason: "attemptTabMerge-odoc")
            }
            return false
        }
        _ = noteWindowAppearedDuringProgrammaticTabGeneration(
            window,
            path: path(for: window) ?? pendingNewTab?.path
        )
        guard let pending = pendingNewTab else { return true }
        guard pending.sourceWindow !== window else {
            ExternalOpenDiagnostic.logRaw("attemptTabMerge skip — window is anchor itself")
            return true
        }
        ExternalOpenDiagnostic.logRaw(
            "attemptTabMerge begin new=\(path(for: window) ?? pending.path) into=\(path(for: pending.sourceWindow) ?? "nil")"
        )
        mergeNewTabWindow(window, into: pending.sourceWindow, pending: pending)
        return true
    }

    private func mergeNewTabWindow(_ window: NSWindow, into anchor: NSWindow, pending: PendingNewTab) {
        // 用 isMergingNewTab 防重入；pending 在 register 之后再清，避免空窗期被当 odoc 杀掉。
        guard !isMergingNewTab else {
            ExternalOpenDiagnostic.logRaw("mergeNewTabWindow skipped — already merging")
            return
        }
        isMergingNewTab = true
        defer { isMergingNewTab = false }

        configureExplorerWindow(window)
        configureExplorerWindow(anchor)
        // 合并进标签组后必须保持可 tab；禁止随后被当成独立窗。
        window.tabbingMode = .preferred
        anchor.tabbingMode = .preferred

        // 先登记 path / 放行世代，再动标签栈——否则 path=nil 会被 shouldKill 误杀。
        registerWindow(window, path: pending.path, sceneKind: .folder)
        lastMergedRevealWindow = window
        _ = noteWindowAppearedDuringProgrammaticTabGeneration(window, path: pending.path)

        if pendingNewTab != nil {
            pendingNewTab = nil
            pendingNewTabSafetyWorkItem?.cancel()
            pendingNewTabSafetyWorkItem = nil
        }

        let preservedFrame = anchor.frame
        beginFrameLock(preservedFrame, windows: [anchor, window])

        let windowAnimation = window.animationBehavior
        let anchorAnimation = anchor.animationBehavior
        window.animationBehavior = .none
        anchor.animationBehavior = .none
        defer {
            window.animationBehavior = windowAnimation
            anchor.animationBehavior = anchorAnimation
        }

        pendingMainTabNavigations[ObjectIdentifier(window)] = PendingMainTabNavigation(
            path: pending.path,
            selectionPath: pending.selectionPath,
            itemsSnapshot: pending.itemsSnapshot
        )

        // 整段合并放进零时长动画组；选中期间抬高 isRevealingMergedTab，挡住 orderFront 拦截。
        isRevealingMergedTab = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false

            // 新窗尚未成为选中标签前不要 orderOut，避免牵连整组标签窗。
            window.setFrame(preservedFrame, display: false)

            if window.tabGroup !== anchor.tabGroup || window.tabGroup == nil {
                anchor.addTabbedWindow(window, ordered: .above)
            }
            // 合并失败时再试一次，避免新标签独立成组后被 prune 误杀旧窗。
            if window.tabGroup !== anchor.tabGroup {
                window.tabbingMode = .preferred
                anchor.tabbingMode = .preferred
                anchor.addTabbedWindow(window, ordered: .above)
            }
            applyLockedFrame(preservedFrame, to: anchor)
            applyLockedFrame(preservedFrame, to: window)

            // 选中新建标签（列表快照已在 init 填好，切换时不应空白闪一下）。
            if let tabGroup = window.tabGroup ?? anchor.tabGroup {
                beginFrameLock(preservedFrame, windows: Array(tabGroup.windows))
                if tabGroup.selectedWindow !== window {
                    tabGroup.selectedWindow = window
                }
            }

            applyLockedFrame(preservedFrame, to: anchor)
            applyLockedFrame(preservedFrame, to: window)
        }
        isRevealingMergedTab = false
        if pending.isExternalReveal {
            lastExternalRevealMergedAt = Date()
            // 短世代即可挡叠壳；过长会让 isProgrammaticTabGenerationActive 吞掉用户「+」。
            extendProgrammaticTabGeneration(by: 0.35)
            // Reveal 已落地：结束长抑制，否则 folder 标签上点「+」会被误杀/无法收养。
            // 尾巴需覆盖 deferred-orphan（约 0.18s）与迟到 odoc 壳，避免误收养成第二目录标签。
            suppressSurplusRestoredWindowsUntil = Date().addingTimeInterval(0.8)
            ExternalOpenDiagnostic.logRaw("external-open suppression end-after-reveal-merge grace=0.8")
        } else {
            // 普通新标签：只挡紧随其后的重复壳，避免下一次「+」隔次失败。
            extendProgrammaticTabGeneration(by: 0.25)
        }
        ExternalOpenDiagnostic.logRaw(
            "tab-generation merged path=\(pending.path) selection=\(pending.selectionPath ?? "nil") win=\(String(ObjectIdentifier(window).hashValue, radix: 16))"
        )
        // 外部 Reveal：合并完成后再 prune，避免在 isMergingNewTab / 标签栈更新中 sync close。
        if pending.isExternalReveal {
            let anchorRef = anchor
            let newTabRef = window
            DispatchQueue.main.async { [weak self] in
                self?.pruneTabGroupAfterExternalReveal(anchor: anchorRef, newTab: newTabRef)
            }
        }

        let shouldActivate = pending.activatesTab
        isRevealingMergedTab = true
        if shouldActivate {
            NSApp.activate(ignoringOtherApps: true)
            if let tabGroup = window.tabGroup ?? anchor.tabGroup {
                tabGroup.selectedWindow = window
            }
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
        } else if !window.isKeyWindow {
            window.makeKey()
        }
        isRevealingMergedTab = false

        // 外部 Reveal 需要稳定前台：不要吞掉后续 orderFront。
        // 内部 ⌘T 仍短暂 suppress，减轻激活→失焦闪动。
        let mergedID = ObjectIdentifier(window)
        let newTab = window
        if !shouldActivate {
            suppressOrderFrontWindowIDs.insert(mergedID)
        }
        beginIgnoreSystemNewWindowForTab(for: pending.isExternalReveal ? 0.35 : 0.25)

        let activationDelays: [TimeInterval] = shouldActivate ? [0.0, 0.05, 0.2, 0.45, 0.9] : [0.0]
        for delay in activationDelays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                if delay >= 0.2 {
                    self.suppressOrderFrontWindowIDs.remove(mergedID)
                }
                // Do not take focus back if the user has already chosen another tab.
                if let group = newTab.tabGroup, group.selectedWindow !== newTab {
                    return
                }
                // The initial activation succeeded; avoid repeatedly disrupting input.
                if NSApp.isActive && newTab.isKeyWindow {
                    return
                }
                if newTab.tabGroup?.selectedWindow !== newTab {
                    newTab.tabGroup?.selectedWindow = newTab
                }
                if shouldActivate {
                    NSApp.activate(ignoringOtherApps: true)
                    self.isRevealingMergedTab = true
                    newTab.orderFrontRegardless()
                    newTab.makeKeyAndOrderFront(nil)
                    self.isRevealingMergedTab = false
                } else if !newTab.isKeyWindow {
                    self.isRevealingMergedTab = true
                    newTab.makeKey()
                    self.isRevealingMergedTab = false
                }
            }
        }

        scheduleFrameLockRelease(after: 0.2, restoring: preservedFrame, window: newTab)
        bumpTabBarRevision()
    }

    /// 供 `NSWindow` setFrame hook 查询：合并期间强制外框不变。
    func lockedFrame(for window: NSWindow) -> NSRect? {
        guard let lock = frameLock else { return nil }
        let windowID = ObjectIdentifier(window)
        if lock.windowTokens.contains(windowID) {
            return lock.frame
        }
        if let group = window.tabGroup, lock.groupTokens.contains(ObjectIdentifier(group)) {
            return lock.frame
        }
        if let group = window.tabGroup {
            for peer in group.windows where lock.windowTokens.contains(ObjectIdentifier(peer)) {
                return lock.frame
            }
        }
        return nil
    }

    private func beginFrameLock(_ frame: NSRect, windows: [NSWindow]) {
        frameLockReleaseWorkItem?.cancel()
        var windowTokens = Set(windows.map { ObjectIdentifier($0) })
        var groupTokens = Set<ObjectIdentifier>()
        for window in windows {
            guard let group = window.tabGroup else { continue }
            groupTokens.insert(ObjectIdentifier(group))
            for peer in group.windows {
                windowTokens.insert(ObjectIdentifier(peer))
            }
        }
        if let existing = frameLock {
            windowTokens.formUnion(existing.windowTokens)
            groupTokens.formUnion(existing.groupTokens)
        }
        frameLock = (frame, windowTokens, groupTokens)
    }

    private func scheduleFrameLockRelease(after delay: TimeInterval, restoring frame: NSRect, window: NSWindow) {
        frameLockReleaseWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.applyLockedFrame(frame, to: window)
            if let selected = window.tabGroup?.selectedWindow {
                self.applyLockedFrame(frame, to: selected)
            }
            self.frameLock = nil
            self.frameLockReleaseWorkItem = nil
        }
        frameLockReleaseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func applyLockedFrame(_ frame: NSRect, to window: NSWindow) {
        let previous = window.animationBehavior
        window.animationBehavior = .none
        window.setFrame(frame, display: false)
        window.animationBehavior = previous
    }

    private func scheduleHideTabBarIfSingleTab(relatedTo closingWindow: NSWindow) {
        // willClose 时 tabGroup 仍可能含即将关闭的窗，延后到下一轮再数。
        let closingID = ObjectIdentifier(closingWindow)
        DispatchQueue.main.async { [weak self] in
            self?.hideTabBarIfSingleTabRemains(excluding: closingID)
        }
    }

    private func hideTabBarIfSingleTabRemains(excluding closingID: ObjectIdentifier) {
        var seenTabGroups = Set<ObjectIdentifier>()
        for window in NSApp.windows {
            guard windowPaths[ObjectIdentifier(window)] != nil || windowSceneKinds[ObjectIdentifier(window)] != nil else {
                continue
            }
            guard window.tabbingMode != .disallowed else { continue }
            guard let tabGroup = window.tabGroup else {
                continue
            }
            let groupID = ObjectIdentifier(tabGroup)
            guard seenTabGroups.insert(groupID).inserted else { continue }

            let remaining = tabGroup.windows.filter { ObjectIdentifier($0) != closingID && !$0.isMiniaturized }
            guard remaining.count <= 1, tabGroup.isTabBarVisible else { continue }
            guard let survivor = remaining.first ?? tabGroup.windows.first else { continue }

            let preservedFrame = survivor.frame
            beginFrameLock(preservedFrame, windows: Array(tabGroup.windows))
            let previous = survivor.animationBehavior
            survivor.animationBehavior = .none
            survivor.toggleTabBar(nil)
            applyLockedFrame(preservedFrame, to: survivor)
            survivor.animationBehavior = previous
            scheduleFrameLockRelease(after: 0.15, restoring: preservedFrame, window: survivor)
            bumpTabBarRevision()
        }
    }

    /// 从当前 key 窗口打开新的独立 Explorer 窗口（⌘N / 菜单 / 工具栏）。
    func openNewWindowFromActiveExplorer() {
        let sourceWindow = NSApp.keyWindow
        let path = path(for: sourceWindow)
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        openNewWindow(path: path, from: sourceWindow)
    }

    /// 新建独立窗口（⌘N / 工具栏「新建窗口」），不合并为标签页。
    func openNewWindow(path: String, from sourceWindow: NSWindow?) {
        pendingOpen = PendingOpen(sourceWindow: sourceWindow, mode: .newWindow)
        guard let openFolderWindow = ExplorerWindowOpenBridge.shared.openFolderWindow else { return }
        openFolderWindow(ExplorerFolderWindowValue(path: path))
    }

    func requestNewWindow(path: String, from sourceWindow: NSWindow?, openWindow: (ExplorerFolderWindowValue) -> Void) {
        pendingOpen = PendingOpen(sourceWindow: sourceWindow, mode: .newWindow)
        openWindow(ExplorerFolderWindowValue(path: path))
    }

    func handleExplorerWindowDidAppear(_ window: NSWindow) {
        configureExplorerWindow(window)

        // Reveal / 程序化新标签合并期间绝不走 ⌘N 拆窗逻辑。
        if pendingNewTab != nil || isProgrammaticTabGenerationActive || isMergingNewTab {
            bumpTabBarRevision()
            return
        }

        guard let pendingOpen else {
            bumpTabBarRevision()
            return
        }

        guard pendingOpen.sourceWindow !== window else {
            return
        }

        guard pendingOpen.mode == .newWindow else { return }

        self.pendingOpen = nil
        ExternalOpenDiagnostic.logRaw("handleExplorerWindowDidAppear detach for ⌘N new window")
        window.tabGroup?.removeWindow(window)
        window.tabbingMode = .disallowed
        window.makeKeyAndOrderFront(nil)

        bumpTabBarRevision()
    }

    func configureExplorerWindow(_ window: NSWindow) {
        // unifiedCompact 工具栏默认带阴影分隔，会与内容区自定义 hairline 叠加显得偏粗。
        window.titlebarSeparatorStyle = .none
        guard window.tabbingMode != .disallowed else { return }
        window.tabbingMode = .preferred
    }

    func showAllTabs(in window: NSWindow?) {
        window?.toggleTabOverview(nil)
    }

    static func tabBarState(for window: NSWindow?) -> ExplorerTabBarState {
        guard let window, window.tabbingMode != .disallowed else {
            return .unavailable
        }

        let tabGroup = window.tabGroup
        let tabCount = tabGroup?.windows.count ?? 1
        let isVisible = tabGroup?.isTabBarVisible ?? false
        return ExplorerTabBarState(
            isVisible: isVisible,
            tabCount: tabCount,
            isTabbingAvailable: true
        )
    }

    func toggleTabBar(in window: NSWindow?) {
        let state = Self.tabBarState(for: window)
        guard state.canToggle else { return }
        window?.toggleTabBar(nil)
        DispatchQueue.main.async { [weak self] in
            self?.bumpTabBarRevision()
        }
    }

    private func bumpTabBarRevision() {
        tabBarRevision &+= 1
        ExplorerTabBarActiveAppearance.scheduleApply()
    }

    private func installTabDoubleClickMonitor() {
        guard tabDoubleClickMonitor == nil else { return }
        tabDoubleClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard event.clickCount == 2 else { return event }
            guard let window = event.window else { return event }
            guard ExplorerTabBarHitTesting.isTabBarClick(event, in: window) else { return event }
            guard Self.isRegisteredExplorerWindow(window) else { return event }
            window.close()
            return nil
        }
    }

    private func installTabRightClickMonitor() {
        guard tabRightClickMonitor == nil else { return }
        tabRightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
            guard let window = event.window else { return event }
            guard ExplorerTabBarHitTesting.isTabBarClick(event, in: window) else { return event }

            // 切换选中会取消系统右键菜单；统一弹出对齐系统的完整菜单。
            let target = ExplorerTabBarHitTesting.activateTabUnderMouse(event: event, in: window)
            ExplorerTabBarHitTesting.popUpTabContextMenu(for: target, event: event)
            return nil
        }
    }

    private static func isRegisteredExplorerWindow(_ window: NSWindow) -> Bool {
        guard window.tabbingMode != .disallowed,
              let tabGroup = window.tabGroup,
              tabGroup.isTabBarVisible,
              tabGroup.windows.count > 1 else {
            return false
        }
        return shared.windowPaths[ObjectIdentifier(window)] != nil
            || shared.windowSceneKinds[ObjectIdentifier(window)] != nil
    }
}

/// 系统标签栏命中检测：与 unified 工具栏区域重叠，需从工具栏右键逻辑中排除。
enum ExplorerTabBarHitTesting {
    private static let tabBarMarkers = [
        "NSTabBar",
        "NSThemeTabBar",
        "NSTabButton",
        "NSThemeTabBarButton",
        "TabButton",
    ]

    /// 类名字符串匹配很贵；优先用 `NSClassFromString` + `isKind(of:)`。
    private static let tabBarClassTypes: [AnyClass] = [
        NSClassFromString("NSTabBar"),
        NSClassFromString("NSThemeTabBar"),
    ].compactMap { $0 }

    private static let tabButtonClassTypes: [AnyClass] = [
        NSClassFromString("NSTabButton"),
        NSClassFromString("NSThemeTabBarButton"),
    ].compactMap { $0 }

    private static var cachedTabBarByWindow = [ObjectIdentifier: WeakNSViewBox]()

    private final class WeakNSViewBox {
        weak var view: NSView?
        init(_ view: NSView) { self.view = view }
    }

    static func isTabBarClick(_ event: NSEvent, in window: NSWindow) -> Bool {
        let screenPoint = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        return isMouseInTabBar(of: window, atScreenPoint: screenPoint, locationInWindow: event.locationInWindow)
    }

    /// 屏幕坐标版命中检测：供标题栏吸附等不经 `NSEvent.window` 的路径排除标签栏。
    static func isMouseInTabBar(of window: NSWindow, atScreenPoint screenPoint: NSPoint) -> Bool {
        let locationInWindow = NSPoint(
            x: screenPoint.x - window.frame.origin.x,
            y: screenPoint.y - window.frame.origin.y
        )
        return isMouseInTabBar(of: window, atScreenPoint: screenPoint, locationInWindow: locationInWindow)
    }

    private static func isMouseInTabBar(
        of window: NSWindow,
        atScreenPoint screenPoint: NSPoint,
        locationInWindow: NSPoint
    ) -> Bool {
        guard window.tabbingMode != .disallowed else { return false }
        guard let tabGroup = window.tabGroup, tabGroup.isTabBarVisible, tabGroup.windows.count > 1 else {
            return false
        }

        if let hitView = hitView(at: locationInWindow, in: window),
           isInsideTabBar(hitView) {
            return true
        }
        return isInTabBarGeometry(screenPoint: screenPoint, in: window)
    }

    @discardableResult
    static func activateTabUnderMouse(event: NSEvent, in window: NSWindow) -> NSWindow {
        guard let tabGroup = window.tabGroup, tabGroup.windows.count > 1 else {
            if !window.isKeyWindow {
                window.makeKeyAndOrderFront(nil)
            }
            return window
        }

        let target = tabWindowUnderMouse(event: event, in: window) ?? window
        if tabGroup.selectedWindow !== target {
            tabGroup.selectedWindow = target
        }
        if !target.isKeyWindow {
            target.makeKeyAndOrderFront(nil)
        }
        return target
    }

    static func tabWindowUnderMouse(event: NSEvent, in window: NSWindow) -> NSWindow? {
        tabWindow(at: event, in: window)
    }

    /// 对齐系统标签栏右键菜单：
    /// 关闭标签页 / 关闭其他 / 关闭右侧 / 移到新窗口 / 显示所有标签页。
    static func popUpTabContextMenu(for window: NSWindow, event: NSEvent) {
        let target = TabBarContextMenuTarget.shared
        target.window = window

        let tabs = window.tabGroup?.windows ?? [window]
        let index = tabs.firstIndex(where: { $0 === window }) ?? 0
        let tabsToRightCount = max(0, tabs.count - index - 1)

        let menu = NSMenu()
        let closeItem = NSMenuItem(
            title: L10n.Toolbar.closeTab,
            action: #selector(TabBarContextMenuTarget.closeTab(_:)),
            keyEquivalent: ""
        )
        closeItem.target = target
        menu.addItem(closeItem)

        let closeOthersItem = NSMenuItem(
            title: L10n.Toolbar.closeOtherTabs,
            action: #selector(TabBarContextMenuTarget.closeOtherTabs(_:)),
            keyEquivalent: ""
        )
        closeOthersItem.target = target
        closeOthersItem.isEnabled = tabs.count > 1
        menu.addItem(closeOthersItem)

        let closeRightItem = NSMenuItem(
            title: L10n.Toolbar.closeTabsToTheRight,
            action: #selector(TabBarContextMenuTarget.closeTabsToTheRight(_:)),
            keyEquivalent: ""
        )
        closeRightItem.target = target
        closeRightItem.isEnabled = tabsToRightCount > 0
        menu.addItem(closeRightItem)

        let moveItem = NSMenuItem(
            title: L10n.Toolbar.moveTabToNewWindow,
            action: #selector(TabBarContextMenuTarget.moveTabToNewWindow(_:)),
            keyEquivalent: ""
        )
        moveItem.target = target
        moveItem.isEnabled = tabs.count > 1
        menu.addItem(moveItem)

        let showAllItem = NSMenuItem(
            title: L10n.Toolbar.showAllTabs,
            action: #selector(TabBarContextMenuTarget.showAllTabs(_:)),
            keyEquivalent: ""
        )
        showAllItem.target = target
        showAllItem.isEnabled = tabs.count > 1
        menu.addItem(showAllItem)

        DispatchQueue.main.async {
            guard let view = window.contentView?.superview ?? window.contentView else { return }
            let screenPoint = NSEvent.mouseLocation
            let windowPoint = window.convertPoint(fromScreen: screenPoint)
            let viewPoint = view.convert(windowPoint, from: nil)
            menu.popUp(positioning: nil, at: viewPoint, in: view)
        }
    }

    private static func tabWindow(at event: NSEvent, in window: NSWindow) -> NSWindow? {
        guard let tabGroup = window.tabGroup else { return nil }
        let tabs = tabGroup.windows
        guard tabs.count > 1 else { return nil }
        guard let index = tabButtonIndex(at: event.locationInWindow, in: window),
              tabs.indices.contains(index) else {
            return nil
        }
        return tabs[index]
    }

    private static func tabButtonIndex(at locationInWindow: NSPoint, in window: NSWindow) -> Int? {
        guard let tabBar = findTabBar(in: window) else { return nil }
        let buttons = tabButtons(in: tabBar)
            .sorted { $0.frame.minX < $1.frame.minX }
        guard !buttons.isEmpty else { return nil }

        for (index, button) in buttons.enumerated() {
            let point = button.convert(locationInWindow, from: nil)
            if button.bounds.contains(point) {
                return index
            }
        }
        return nil
    }

    /// 供活动标签样式与命中检测共用。
    static func findTabBarView(in window: NSWindow) -> NSView? {
        findTabBar(in: window)
    }

    /// 供活动标签样式与命中检测共用（未排序）。
    static func tabButtonViews(in tabBar: NSView) -> [NSView] {
        tabButtons(in: tabBar)
    }

    private static func findTabBar(in window: NSWindow) -> NSView? {
        let windowID = ObjectIdentifier(window)
        if let cached = cachedTabBarByWindow[windowID]?.view,
           cached.window === window {
            return cached
        }
        guard let root = window.contentView?.superview else { return nil }
        let found = findSubview(in: root, matching: isTabBarView(_:))
        if let found {
            cachedTabBarByWindow[windowID] = WeakNSViewBox(found)
        } else {
            cachedTabBarByWindow.removeValue(forKey: windowID)
        }
        // 顺带清掉已释放窗口的缓存，避免字典随标签数无限涨。
        if cachedTabBarByWindow.count > 16 {
            cachedTabBarByWindow = cachedTabBarByWindow.filter { $0.value.view != nil }
        }
        return found
    }

    private static func isTabBarView(_ view: NSView) -> Bool {
        for type in tabBarClassTypes where view.isKind(of: type) {
            return true
        }
        // 私有类名随系统版本可能变化；仅作后备，避免热路径上无谓 String(describing:)。
        let name = String(describing: type(of: view))
        return tabBarMarkers.contains(where: { name.contains($0) && !$0.contains("Button") })
            || name.contains("NSTabBar")
            || name.contains("NSThemeTabBar")
    }

    private static func tabButtons(in tabBar: NSView) -> [NSView] {
        var result: [NSView] = []
        collectTabButtons(from: tabBar, into: &result)
        if !result.isEmpty { return result }

        // 退化：用可点的子视图近似标签按钮。
        return tabBar.subviews.filter { subview in
            if tabButtonClassTypes.contains(where: { subview.isKind(of: $0) }) {
                return true
            }
            let name = String(describing: type(of: subview))
            return name.contains("Tab") || subview is NSButton || subview.gestureRecognizers.isEmpty == false
        }
    }

    private static func collectTabButtons(from view: NSView, into result: inout [NSView]) {
        let name = String(describing: type(of: view))
        // 「+」按钮类名也含 TabButton，必须排除，否则下标与 tabGroup.windows 错位。
        if name.contains("NewTab") {
            return
        }
        if tabButtonClassTypes.contains(where: { view.isKind(of: $0) })
            || name.contains("TabButton")
            || name.contains("NSTabButton") {
            result.append(view)
            return
        }
        for subview in view.subviews {
            collectTabButtons(from: subview, into: &result)
        }
    }

    private static func findSubview(in root: NSView, matching: (NSView) -> Bool) -> NSView? {
        if matching(root) { return root }
        for subview in root.subviews {
            if let found = findSubview(in: subview, matching: matching) {
                return found
            }
        }
        return nil
    }

    private static func isInsideTabBar(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let node = current {
            if isTabBarView(node) { return true }
            for type in tabButtonClassTypes where node.isKind(of: type) {
                return true
            }
            let name = String(describing: type(of: node))
            if tabBarMarkers.contains(where: { name.contains($0) }) {
                return true
            }
            current = node.superview
        }
        return false
    }

    private static func isInTabBarGeometry(screenPoint: NSPoint, in window: NSWindow) -> Bool {
        guard window.frame.contains(screenPoint) else { return false }

        let windowPoint = NSPoint(
            x: screenPoint.x - window.frame.origin.x,
            y: screenPoint.y - window.frame.origin.y
        )
        // 标签栏紧贴 contentLayoutRect 上方；略放宽高度，覆盖上半段标签。
        let contentTop = window.contentLayoutRect.maxY
        let tabBarHeight: CGFloat = 40
        let windowTop = window.frame.height
        return windowPoint.y >= contentTop
            && windowPoint.y <= min(contentTop + tabBarHeight, windowTop)
    }

    private static func hitView(at locationInWindow: NSPoint, in window: NSWindow) -> NSView? {
        guard let root = window.contentView?.superview else { return nil }
        let point = root.convert(locationInWindow, from: nil)
        return root.hitTest(point)
    }
}

private final class TabBarContextMenuTarget: NSObject {
    static let shared = TabBarContextMenuTarget()
    weak var window: NSWindow?

    @objc func closeTab(_ sender: Any?) {
        window?.performClose(nil)
        window = nil
    }

    @objc func closeOtherTabs(_ sender: Any?) {
        guard let window, let tabGroup = window.tabGroup else { return }
        let others = tabGroup.windows.filter { $0 !== window }
        for other in others {
            other.performClose(nil)
        }
        self.window = nil
    }

    @objc func closeTabsToTheRight(_ sender: Any?) {
        guard let window, let tabGroup = window.tabGroup else { return }
        let tabs = tabGroup.windows
        guard let index = tabs.firstIndex(where: { $0 === window }) else { return }
        let toClose = Array(tabs.suffix(from: index + 1))
        for other in toClose {
            other.performClose(nil)
        }
        self.window = nil
    }

    @objc func moveTabToNewWindow(_ sender: Any?) {
        guard let window else { return }
        window.moveTabToNewWindow(nil)
        // 与 ⌘N 独立窗一致：移出后不再参与标签合并。
        window.tabbingMode = .disallowed
        window.makeKeyAndOrderFront(nil)
        self.window = nil
    }

    @objc func showAllTabs(_ sender: Any?) {
        window?.toggleTabOverview(nil)
        self.window = nil
    }
}

/// 把 TabCenter revision 观察下沉到叶子，避免 ContentView 整树随标签栏变更重绘。
struct ExplorerTabBarRevisionObserver: View {
    @ObservedObject private var center = ExplorerWindowTabCenter.shared
    let hostWindow: NSWindow?
    @Binding var state: ExplorerTabBarState

    var body: some View {
        Color.clear
            .onAppear(perform: sync)
            .onChange(of: center.tabBarRevision) { _ in
                sync()
            }
    }

    private func sync() {
        let newState = ExplorerWindowTabCenter.tabBarState(for: hostWindow)
        if state != newState {
            state = newState
        }
    }
}
