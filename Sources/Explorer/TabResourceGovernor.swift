import AppKit
import FileList
import Foundation

/// 多标签资源回收：关到只剩一个浏览标签时，把进程级缓存与注册表压回接近单标签占用。
@MainActor
enum TabResourceGovernor {
    private static var lastRecoveryAt: Date?

    /// 在标签关闭后调用；若进程内已登记的浏览窗 ≤ 1，则触发温和回收。
    static func recoverIfSingleExplorerTabRemains(excluding closingWindow: NSWindow? = nil) {
        let closingID = closingWindow.map(ObjectIdentifier.init)
        let explorerWindows = NSApp.windows.filter { window in
            if let closingID, ObjectIdentifier(window) == closingID { return false }
            return ExplorerWindowTabCenter.shared.path(for: window) != nil
        }
        guard explorerWindows.count <= 1 else { return }

        let now = Date()
        if let last = lastRecoveryAt, now.timeIntervalSince(last) < 1.0 {
            return
        }
        lastRecoveryAt = now

        FileListFocusRegistry.pruneStaleEntries()
        AppMemoryPressure.respond(level: .warning)
        HoverPreviewCache.shared.removeAll()
    }
}
