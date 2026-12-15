import AppKit
import Foundation

/// 非前台浏览窗休眠：暂停可恢复的重活，前台再续跑。
/// 多窗（原「多标签」）场景下，非 key 窗口不应继续扫目录 / 跑全文搜索 / 占着预览解码。
@MainActor
enum TabHibernator {
    static func suspend(
        hostWindowID: UUID,
        pauseSecondaryFSEvents: () -> Void,
        pauseContentSearch: () -> Void,
        deferHeavyRightPanels: () -> Void
    ) {
        PreviewSessionStore.shared.suspendInlineLoadedContent(forHostWindowID: hostWindowID)
        pauseSecondaryFSEvents()
        pauseContentSearch()
        if PreviewSessionStore.shared.inlineSessionWithUnsavedTextEdits(hostWindowID: hostWindowID) == nil {
            deferHeavyRightPanels()
        }
    }

    static func resume(
        hostWindowID: UUID,
        resumeSecondaryFSEvents: () -> Void,
        resumeContentSearch: () -> Void,
        clearDeferredHeavyRightPanels: @escaping () -> Void
    ) {
        // 先亮占位，下一帧再挂重面板，避免切回首帧被预览拖住。
        DispatchQueue.main.async {
            clearDeferredHeavyRightPanels()
        }
        PreviewSessionStore.shared.reloadSuspendedInlineSessions(forHostWindowID: hostWindowID)
        resumeSecondaryFSEvents()
        resumeContentSearch()
    }
}
