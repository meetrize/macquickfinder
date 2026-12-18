import AppKit
import FileList
import Foundation

/// 非前台浏览窗休眠：暂停可恢复的重活，前台再续跑。
/// 多窗场景下，非 key 窗口不应继续扫目录 / 跑全文搜索 / 占着预览解码。
@MainActor
enum TabHibernator {
    /// 短于此时长的 resign→become 视为弹层/短暂失焦，跳过休眠与风暴式恢复。
    private static let softResignNanoseconds: UInt64 = 250_000_000
    private static var softResignTasks: [UUID: Task<Void, Never>] = [:]
    private static var resumeTasks: [UUID: Task<Void, Never>] = [:]

    static func suspend(
        hostWindowID: UUID,
        pauseSecondaryFSEvents: @escaping () -> Void,
        pauseContentSearch: @escaping () -> Void,
        deferHeavyRightPanels: @escaping () -> Void
    ) {
        softResignTasks[hostWindowID]?.cancel()
        resumeTasks[hostWindowID]?.cancel()

        softResignTasks[hostWindowID] = Task { @MainActor in
            try? await Task.sleep(nanoseconds: softResignNanoseconds)
            guard !Task.isCancelled else { return }

            // 失焦不得 unload 内联预览：窗口仍可见时清内容会落成「无法预览」，
            // 且与「失去焦点时预览保持不变」的产品预期冲突。内存压力走 respondToMemoryPressure。
            pauseSecondaryFSEvents()
            pauseContentSearch()
            // 不再把右栏整棵 SwiftUI 树卸成 Color.clear：
            // 失焦后 AI / Output / 预览壳需保持可见；历史 sheet 也依赖宿主仍在。
            _ = deferHeavyRightPanels
            // 失活窗主动吐出进程级可重建缓存（缩略图/悬停等），避免多窗 RSS 叠加。
            AppIdleMemoryReclaimer.reclaim(reason: .hibernate)
            softResignTasks[hostWindowID] = nil
        }
    }

    static func resume(
        hostWindowID: UUID,
        resumeSecondaryFSEvents: @escaping () -> Void,
        resumeContentSearch: @escaping () -> Void,
        clearDeferredHeavyRightPanels: @escaping () -> Void
    ) {
        // 若仍在 soft-resign 窗口内，取消休眠，避免弹层导致预览被卸掉。
        if let soft = softResignTasks[hostWindowID] {
            soft.cancel()
            softResignTasks[hostWindowID] = nil
            return
        }

        resumeTasks[hostWindowID]?.cancel()
        resumeTasks[hostWindowID] = Task { @MainActor in
            // 1) 先恢复右栏占位
            clearDeferredHeavyRightPanels()
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled else { return }

            // 2) 副栏监视 / 搜索
            resumeSecondaryFSEvents()
            try? await Task.sleep(nanoseconds: 32_000_000)
            guard !Task.isCancelled else { return }

            // 3) 若曾因内存压力等挂起预览，切回时补载（失焦路径不再主动挂起）
            PreviewSessionStore.shared.reloadSuspendedInlineSessions(forHostWindowID: hostWindowID)
            try? await Task.sleep(nanoseconds: 48_000_000)
            guard !Task.isCancelled else { return }

            resumeContentSearch()
            AppIdleMemoryReclaimer.noteUserActivity()
            resumeTasks[hostWindowID] = nil
        }
    }

    static func cancelPending(for hostWindowID: UUID) {
        softResignTasks[hostWindowID]?.cancel()
        softResignTasks[hostWindowID] = nil
        resumeTasks[hostWindowID]?.cancel()
        resumeTasks[hostWindowID] = nil
    }
}
