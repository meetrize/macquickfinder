import AppKit
import Foundation

/// 多文件列表并存时的焦点与广播注册表。
///
/// - **active**：接收全局动作（重命名、快搜循环等）的当前栏控制器
/// - **selected / front window**：当前 key 浏览窗内的列表；元数据刷新应只打这里
/// - **all**：仅用于确需跨窗口同步的少数场景
///
/// 单栏时行为与旧 `FileListTableController.shared` 一致（后创建 / 获焦者成为 active）。
/// 约定：仅在主线程读写（与 AppKit 列表生命周期一致）。
public enum FileListFocusRegistry {
    private static var tableBoxes: [WeakTableBox] = []
    private static var thumbnailBoxes: [WeakThumbnailBox] = []
    private static weak var activeTableRef: FileListTableController?
    private static weak var activeThumbnailRef: FileListThumbnailController?
    /// 绕过 SwiftUI Commands 对 ⌘A 的陈旧绑定：文件列表获焦时本地消费全选。
    private static var selectAllKeyMonitor: Any?

    // MARK: - Active (keyboard / rename / quick search)

    public static var activeTable: FileListTableController? {
        prune()
        return activeTableRef ?? tableBoxes.reversed().compactMap(\.value).first
    }

    public static var activeThumbnail: FileListThumbnailController? {
        prune()
        return activeThumbnailRef ?? thumbnailBoxes.reversed().compactMap(\.value).first
    }

    // MARK: - All live controllers

    public static var allTables: [FileListTableController] {
        prune()
        return tableBoxes.compactMap(\.value)
    }

    public static var allThumbnails: [FileListThumbnailController] {
        prune()
        return thumbnailBoxes.compactMap(\.value)
    }

    /// 判断窗口是否为当前应刷新 UI 的前台浏览窗（多窗口时仅 key 窗）。
    public static func isSelectedTabWindow(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        if window.isKeyWindow || window.isMainWindow { return true }
        // 冷启动/激活中 keyWindow 常为 nil：允许可见浏览窗完成首帧列表与选中同步。
        if NSApp.keyWindow == nil {
            return window.isVisible
        }
        return false
    }

    // MARK: - Registration

    public static func register(_ controller: FileListTableController) {
        prune()
        if !tableBoxes.contains(where: { $0.value === controller }) {
            tableBoxes.append(WeakTableBox(controller))
        }
        activeTableRef = controller
        ensureSelectAllShortcutMonitorInstalled()
    }

    public static func register(_ controller: FileListThumbnailController) {
        prune()
        if !thumbnailBoxes.contains(where: { $0.value === controller }) {
            thumbnailBoxes.append(WeakThumbnailBox(controller))
        }
        activeThumbnailRef = controller
        ensureSelectAllShortcutMonitorInstalled()
    }

    public static func unregister(_ controller: FileListTableController) {
        tableBoxes.removeAll { $0.value == nil || $0.value === controller }
        if activeTableRef === controller {
            activeTableRef = tableBoxes.compactMap(\.value).last
        }
    }

    public static func unregister(_ controller: FileListThumbnailController) {
        thumbnailBoxes.removeAll { $0.value == nil || $0.value === controller }
        if activeThumbnailRef === controller {
            activeThumbnailRef = thumbnailBoxes.compactMap(\.value).last
        }
    }

    /// 主动清理已释放控制器的弱引用槽（关标签回收时调用）。
    public static func pruneStaleEntries() {
        prune()
    }

    public static func claimActive(_ controller: FileListTableController) {
        if !tableBoxes.contains(where: { $0.value === controller }) {
            tableBoxes.append(WeakTableBox(controller))
        }
        activeTableRef = controller
    }

    public static func claimActive(_ controller: FileListThumbnailController) {
        if !thumbnailBoxes.contains(where: { $0.value === controller }) {
            thumbnailBoxes.append(WeakThumbnailBox(controller))
        }
        activeThumbnailRef = controller
    }

    // MARK: - Broadcast helpers

    public static func forEachTable(_ body: (FileListTableController) -> Void) {
        for table in allTables {
            body(table)
        }
    }

    public static func forEachThumbnail(_ body: (FileListThumbnailController) -> Void) {
        for thumbnail in allThumbnails {
            body(thumbnail)
        }
    }

    /// 仅刷新当前前台窗内的列表（含双栏同窗的两个表）；跳过后台窗以避免 O(窗口数) 主线程开销。
    public static func forEachSelectedTabTable(_ body: (FileListTableController) -> Void) {
        for table in allTables where table.isInSelectedTabWindow {
            body(table)
        }
    }

    public static func forEachSelectedTabThumbnail(_ body: (FileListThumbnailController) -> Void) {
        for thumbnail in allThumbnails where thumbnail.isInSelectedTabWindow {
            body(thumbnail)
        }
    }

    /// 前台窗内列表是否仍在鼠标点选/框选/拖拽中。预览上屏应避开这段时间。
    public static var isAnySelectedTabListPointerActive: Bool {
        for table in allTables where table.isInSelectedTabWindow {
            if table.isUserPointerActive { return true }
        }
        for thumbnail in allThumbnails where thumbnail.isInSelectedTabWindow {
            if thumbnail.isUserPointerActive { return true }
        }
        return false
    }

    // MARK: - Private

    private static func prune() {
        tableBoxes.removeAll { $0.value == nil }
        thumbnailBoxes.removeAll { $0.value == nil }
        if activeTableRef == nil {
            activeTableRef = tableBoxes.compactMap(\.value).last
        }
        if activeThumbnailRef == nil {
            activeThumbnailRef = thumbnailBoxes.compactMap(\.value).last
        }
    }

    private static func ensureSelectAllShortcutMonitorInstalled() {
        guard selectAllKeyMonitor == nil else { return }
        selectAllKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isCommandA(event) else { return event }
            // 文本输入 / 可选文本仍优先全选文字。
            if isTextEditingFirstResponder() { return event }
            if let table = focusedTableController() {
                table.selectAllVisibleRows()
                return nil
            }
            if let thumbnail = focusedThumbnailController() {
                thumbnail.selectAllVisibleItems()
                return nil
            }
            return event
        }
    }

    private static func isCommandA(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              !flags.contains(.option),
              !flags.contains(.control),
              !flags.contains(.shift) else { return false }
        return event.charactersIgnoringModifiers?.lowercased() == "a"
    }

    private static func isTextEditingFirstResponder() -> Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        if responder is NSTextView { return true }
        if let field = responder as? NSTextField, field.isEditable || field.isSelectable {
            return true
        }
        return false
    }

    private static func focusedTableController() -> FileListTableController? {
        prune()
        guard let responder = NSApp.keyWindow?.firstResponder else { return nil }
        for table in allTables where table.isInSelectedTabWindow {
            guard let tableView = table.tableView else { continue }
            if responder === tableView || isDescendant(responder, of: tableView) {
                return table
            }
        }
        return nil
    }

    private static func focusedThumbnailController() -> FileListThumbnailController? {
        prune()
        guard let responder = NSApp.keyWindow?.firstResponder else { return nil }
        for thumbnail in allThumbnails where thumbnail.isInSelectedTabWindow {
            guard let collectionView = thumbnail.collectionView else { continue }
            if responder === collectionView || isDescendant(responder, of: collectionView) {
                return thumbnail
            }
        }
        return nil
    }

    private static func isDescendant(_ responder: NSResponder, of root: NSView) -> Bool {
        var current: NSResponder? = responder
        while let view = current as? NSView {
            if view === root { return true }
            current = view.superview
        }
        return false
    }
}

private final class WeakTableBox {
    weak var value: FileListTableController?
    init(_ value: FileListTableController) { self.value = value }
}

private final class WeakThumbnailBox {
    weak var value: FileListThumbnailController?
    init(_ value: FileListThumbnailController) { self.value = value }
}
