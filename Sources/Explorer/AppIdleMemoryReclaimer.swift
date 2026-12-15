import AppKit
import FileList
import Foundation

/// 应用失活 / 长时间空闲时主动清可重建缓存，把 RSS 压回接近冷启动。
@MainActor
enum AppIdleMemoryReclaimer {
    private static var isInstalled = false
    private static var idleTask: Task<Void, Never>?
    /// 前台空闲多久后做一次温和回收。
    private static let idleReclaimNanoseconds: UInt64 = 45_000_000_000
    private static var observers: [NSObjectProtocol] = []

    static func installIfNeeded() {
        guard !isInstalled else { return }
        isInstalled = true

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                idleTask?.cancel()
                reclaim(reason: .resignActive)
            }
        })
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                noteUserActivity()
            }
        })
        noteUserActivity()
    }

    /// 用户有交互时重置空闲计时（由关键路径调用，可低频）。
    static func noteUserActivity() {
        idleTask?.cancel()
        idleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: idleReclaimNanoseconds)
            guard !Task.isCancelled else { return }
            guard NSApp.isActive else { return }
            reclaim(reason: .idle)
        }
    }

    enum Reason {
        case resignActive
        case idle
        case hibernate
    }

    static func reclaim(reason: Reason) {
        switch reason {
        case .resignActive, .hibernate:
            // 失活：清缩略图内存、悬停、语法/Mermaid；不强制卸前台预览（可能仍可见）。
            ThumbnailGenerator.shared.clearMemoryCache()
            HoverPreviewCache.shared.removeAll()
            TextSyntaxHighlighter.clearCache()
            MermaidPreviewCache.shared.clear()
            FileListWorkspaceIconCache.clearAll()
            MarkdownPreviewMermaidRenderer.shared.clearCachesOnMemoryPressure()
            Task {
                await DirectoryMetadataScheduler.trimCachesOnMemoryPressure()
            }
        case .idle:
            // 空闲：更温和——缩略图/悬停裁半即可，避免立刻回读磁盘。
            ThumbnailGenerator.shared.clearMemoryCache()
            HoverPreviewCache.shared.trimToHalf()
            TextSyntaxHighlighter.clearCache()
            MermaidPreviewCache.shared.clear()
        }
    }
}
