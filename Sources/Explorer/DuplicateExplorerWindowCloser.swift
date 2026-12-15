import AppKit

/// 外部 Reveal 时可能叠出多余壳窗；按策略保留目标实例。
@MainActor
enum DuplicateExplorerWindowCloser {
    static func scheduleCoalesce(keeping request: ExternalFolderOpenCenter.OpenRequest) {
        for delay in [0.35, 0.7, 1.2] as [TimeInterval] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                coalesce(keeping: request)
            }
        }
    }

    /// 关掉与 keeper 同路径的其它浏览窗，以及 nil path 壳。
    static func closeDetachedBrowserWindows(keeping keeper: NSWindow) {
        let keeperPath = ExplorerWindowTabCenter.shared.path(for: keeper).map {
            ExternalSelectionPathMatcher.standardizedPath($0)
        }

        for window in NSApp.windows {
            guard window !== keeper else { continue }
            guard isExplorerBrowserWindow(window) || isRegisteredOrDetachedExplorer(window) else {
                continue
            }

            let path = ExplorerWindowTabCenter.shared.path(for: window).map {
                ExternalSelectionPathMatcher.standardizedPath($0)
            }
            let isNilShell = path == nil
            let duplicatesKeeperPath = path != nil && path == keeperPath

            guard isNilShell || duplicatesKeeperPath else {
                continue
            }

            ExternalOpenDiagnostic.logRaw(
                "coalesce close detached browser path=\(path ?? "nil")"
            )
            ExplorerWindowTabCenter.shared.closeSurplusWindow(window, reason: "coalesce-detached")
        }
    }

    private static func isRegisteredOrDetachedExplorer(_ window: NSWindow) -> Bool {
        guard window.canBecomeKey else { return false }
        let kind = ExplorerWindowTabCenter.shared.sceneKind(for: window)
        if kind == .main || kind == .folder { return true }
        return ExplorerWindowTabCenter.shared.path(for: window) != nil
    }

    private static func coalesce(keeping request: ExternalFolderOpenCenter.OpenRequest) {
        let expectedDirectory = ExternalSelectionPathMatcher.standardizedPath(request.directoryPath)
        let browserWindows = NSApp.windows.filter(isExplorerBrowserWindow)
        guard !browserWindows.isEmpty else { return }

        if let keeper = ExplorerWindowTabCenter.shared.windowShowingDirectory(expectedDirectory)
            ?? preferredKeeper(among: browserWindows, expectedDirectory: expectedDirectory)
        {
            closeDetachedBrowserWindows(keeping: keeper)
            ExplorerWindowTabCenter.shared.activateExplorerWindow(keeper)
        }
    }

    private static func preferredKeeper(
        among windows: [NSWindow],
        expectedDirectory: String
    ) -> NSWindow? {
        let matchingDirectory = windows.filter { window in
            guard let path = ExplorerWindowTabCenter.shared.path(for: window) else {
                return false
            }
            return ExternalSelectionPathMatcher.standardizedPath(path) == expectedDirectory
        }
        if let keyMatch = matchingDirectory.first(where: { $0 == NSApp.keyWindow }) {
            return keyMatch
        }
        if let firstMatch = matchingDirectory.first {
            return firstMatch
        }
        return NSApp.keyWindow ?? windows.first
    }

    private static func isExplorerBrowserWindow(_ window: NSWindow) -> Bool {
        guard window.isVisible || window.isMiniaturized, window.canBecomeKey else {
            return false
        }
        let sceneKind = ExplorerWindowTabCenter.shared.sceneKind(for: window)
        if sceneKind == .main || sceneKind == .folder {
            return true
        }
        return ExplorerWindowTabCenter.shared.path(for: window) != nil
    }
}
