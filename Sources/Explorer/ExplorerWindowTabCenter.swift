import AppKit
import SwiftUI

/// 管理 Explorer 浏览窗口的注册、激活与新建独立窗口（不再支持多标签）。
@MainActor
final class ExplorerWindowTabCenter: ObservableObject {
    static let shared = ExplorerWindowTabCenter()

    enum OpenMode {
        case newWindow
    }

    private struct PendingOpen {
        weak var sourceWindow: NSWindow?
        let mode: OpenMode
    }

    private var pendingOpen: PendingOpen?
    private var windowPaths: [ObjectIdentifier: String] = [:]
    private var windowSceneKinds: [ObjectIdentifier: ExplorerWindowSceneKind] = [:]
    private var forceActivateGeneration: UInt = 0
    private var forceActivateWindowID: ObjectIdentifier?
    private var notificationObservers: [NSObjectProtocol] = []

    /// 外部 odoc/Reveal 投递期间：禁止再冒出 untitled / restored 主窗。
    private var suppressSurplusRestoredWindowsUntil: Date?

    private init() {
        NSWindowSnapFrameHook.installIfNeeded()
        let center = NotificationCenter.default
        notificationObservers = [
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                Task { @MainActor in
                    let id = ObjectIdentifier(window)
                    self?.windowPaths.removeValue(forKey: id)
                    self?.windowSceneKinds.removeValue(forKey: id)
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
        configureExplorerWindow(window)
        // representedURL 会带出文档代理图标；标题改由自定义控件处理，隐藏系统图标。
        hideDocumentProxyIcon(on: window)
    }

    func path(for window: NSWindow?) -> String? {
        guard let window else { return nil }
        return windowPaths[ObjectIdentifier(window)]
    }

    func sceneKind(for window: NSWindow?) -> ExplorerWindowSceneKind {
        guard let window else { return .main }
        return windowSceneKinds[ObjectIdentifier(window)] ?? .main
    }

    /// 已注册且当前浏览目录等于 `directoryPath` 的窗口（优先 key / 前台）。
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
            if let key = NSApp.keyWindow, pool.contains(where: { $0 === key }) {
                return key
            }
            if let anchor, pool.contains(where: { $0 === anchor }) {
                return anchor
            }
            return pool.min(by: { $0.orderedIndex < $1.orderedIndex })
        }

        if let anchor, let best = pickBest(in: matches.filter { $0 === anchor }) {
            return best
        }
        return pickBest(in: matches)
    }

    /// 将浏览窗提到前台（外部 Reveal / 单窗口跳转）。
    func activateExplorerWindow(_ window: NSWindow, forceFrontmost: Bool = false) {
        configureExplorerWindow(window)

        let needsForce = forceFrontmost || !NSApp.isActive
        bringExplorerWindowToFront(window, force: needsForce)

        ExternalOpenDiagnostic.logRaw(
            "activateExplorerWindow path=\(path(for: window) ?? "nil") key=\(window.isKeyWindow) active=\(NSApp.isActive) force=\(needsForce)"
        )

        if needsForce {
            forceActivateGeneration &+= 1
            let generation = forceActivateGeneration
            forceActivateWindowID = ObjectIdentifier(window)
            for delay in [0.05, 0.25, 0.6] as [TimeInterval] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak window] in
                    guard let window, window.isVisible || window.isMiniaturized else { return }
                    guard generation == self.forceActivateGeneration else { return }
                    guard ObjectIdentifier(window) == self.forceActivateWindowID else { return }
                    if NSApp.isActive, window.isKeyWindow {
                        return
                    }
                    if window.isMiniaturized {
                        window.deminiaturize(nil)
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
                self.bringExplorerWindowToFront(window, force: false)
            }
        }
    }

    private func bringExplorerWindowToFront(_ window: NSWindow, force: Bool) {
        NSApp.unhide(nil)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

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
    }

    /// 关掉多余壳窗（odoc 叠出等）。
    func closeSurplusWindow(_ window: NSWindow, reason: String) {
        if ExternalFolderOpenCenter.shared.isPendingDeliveryWindow(window) {
            ExternalOpenDiagnostic.logRaw(
                "close surplus skipped — pending delivery target reason=\(reason)"
            )
            return
        }
        ExternalOpenDiagnostic.logRaw(
            "close surplus window reason=\(reason) path=\(path(for: window) ?? "nil")"
        )
        NSApp.activate(ignoringOtherApps: true)
        window.tabbingMode = .disallowed
        window.alphaValue = 0
        window.orderOut(nil)
        DispatchQueue.main.async {
            window.close()
            NSApp.activate(ignoringOtherApps: true)
        }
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
            return false
        }
    }

    /// 外部文档/Reveal 到达前后调用：后续多余 restored 主窗一律关闭。
    func beginExternalDocumentOpenSuppression(duration: TimeInterval = 2.5) {
        suppressSurplusRestoredWindowsUntil = Date().addingTimeInterval(duration)
        ExternalOpenDiagnostic.logRaw("external-open suppression begin duration=\(duration)")
    }

    var isExternalOpenSuppressionActive: Bool {
        guard let until = suppressSurplusRestoredWindowsUntil else { return false }
        return Date() < until
    }

    /// 已有浏览会话时，无参 main 的 restored 启动是 odoc 叠出来的第二窗，应关闭。
    func shouldRejectSurplusRestoredMainWindow() -> Bool {
        return hasRegisteredWindows
    }

    /// hostWindow 挂上后二次确认：已登记的窗是 SwiftUI 重建，不是 surplus。
    func shouldCloseAsSurplusRestoredWindow(_ window: NSWindow) -> Bool {
        if path(for: window) != nil { return false }
        if windowSceneKinds[ObjectIdentifier(window)] != nil { return false }
        return hasRegisteredWindows
    }

    /// 清空遗留 ⌘N pending，避免下一扇窗被误判。
    func clearStalePendingOpen(reason: String) {
        guard pendingOpen != nil else { return }
        ExternalOpenDiagnostic.logRaw("clear stale pendingOpen reason=\(reason)")
        pendingOpen = nil
    }

    /// odoc 叠出的无 path 浏览主窗：仅在外部 open 抑制期内、且确认为浏览窗时才杀。
    func shouldKillSurplusOdocWindow(_ window: NSWindow) -> Bool {
        if path(for: window) != nil { return false }
        if ExternalFolderOpenCenter.shared.isPendingDeliveryWindow(window) {
            return false
        }
        guard let until = suppressSurplusRestoredWindowsUntil, Date() < until else {
            return false
        }
        guard hasRegisteredWindows || ExternalFolderOpenCenter.shared.isSessionEstablished else {
            return false
        }
        if window is NSPanel { return false }
        if window.level != .normal { return false }
        if window.styleMask.contains(.nonactivatingPanel) { return false }
        if !window.styleMask.contains(.titled) { return false }
        if !window.canBecomeKey { return false }
        return true
    }

    /// 从当前 key 窗口打开新的独立 Explorer 窗口（⌘N / 菜单 / 工具栏）。
    func openNewWindowFromActiveExplorer() {
        let sourceWindow = NSApp.keyWindow
        let path = path(for: sourceWindow)
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        openNewWindow(path: path, from: sourceWindow)
    }

    /// 新建独立窗口（⌘N / 工具栏「新建窗口」/ 外部打开默认路径）。
    func openNewWindow(
        path: String,
        selectionPath: String? = nil,
        from sourceWindow: NSWindow?
    ) {
        pendingOpen = PendingOpen(sourceWindow: sourceWindow, mode: .newWindow)
        guard let openFolderWindow = ExplorerWindowOpenBridge.shared.openFolderWindow else { return }
        openFolderWindow(ExplorerFolderWindowValue(path: path, selectionPath: selectionPath))
    }

    func requestNewWindow(path: String, from sourceWindow: NSWindow?, openWindow: (ExplorerFolderWindowValue) -> Void) {
        pendingOpen = PendingOpen(sourceWindow: sourceWindow, mode: .newWindow)
        openWindow(ExplorerFolderWindowValue(path: path))
    }

    func handleExplorerWindowDidAppear(_ window: NSWindow) {
        configureExplorerWindow(window)

        guard let pendingOpen else { return }
        guard pendingOpen.sourceWindow !== window else { return }
        guard pendingOpen.mode == .newWindow else { return }

        self.pendingOpen = nil
        ExternalOpenDiagnostic.logRaw("handleExplorerWindowDidAppear detach for ⌘N new window")
        window.tabGroup?.removeWindow(window)
        window.tabbingMode = .disallowed
        window.makeKeyAndOrderFront(nil)
    }

    func configureExplorerWindow(_ window: NSWindow) {
        // unifiedCompact 工具栏默认带阴影分隔，会与内容区自定义 hairline 叠加显得偏粗。
        window.titlebarSeparatorStyle = .none
        // 禁用系统多标签；所有浏览窗均为独立窗口。
        window.tabbingMode = .disallowed
        // 系统标题已由自定义控件替代；隐藏可减少工具栏右侧残留占位。
        window.titleVisibility = .hidden
        hideDocumentProxyIcon(on: window)
        pinToolbarContentToTrailingEdge(on: window)
    }

    /// 隐藏悬停时出现在标题左侧的文件夹代理图标。
    func hideDocumentProxyIcon(on window: NSWindow) {
        let apply = {
            guard let button = window.standardWindowButton(.documentIconButton) else { return }
            button.isHidden = true
            button.alphaValue = 0
            button.isEnabled = false
        }
        apply()
        // representedURL / title 更新后 AppKit 可能再次显示代理按钮。
        DispatchQueue.main.async(execute: apply)
    }

    /// 去掉工具栏末尾多余的 Flexible Space，避免主工具区右侧空一截。
    func pinToolbarContentToTrailingEdge(on window: NSWindow) {
        let trim = { [weak window] in
            guard let toolbar = window?.toolbar else { return }
            let items = toolbar.items
            guard !items.isEmpty else { return }

            var lastContentIndex = -1
            for (index, item) in items.enumerated() {
                let id = item.itemIdentifier
                if id != .flexibleSpace, id != .space {
                    lastContentIndex = index
                }
            }
            guard lastContentIndex >= 0 else { return }

            for index in stride(from: items.count - 1, through: lastContentIndex + 1, by: -1) {
                let id = toolbar.items[index].itemIdentifier
                if id == .flexibleSpace || id == .space {
                    toolbar.removeItem(at: index)
                }
            }
        }
        trim()
        DispatchQueue.main.async(execute: trim)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: trim)
    }
}
