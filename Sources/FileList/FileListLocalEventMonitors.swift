import AppKit
import Foundation

/// 进程级 AppKit local event monitors。
///
/// 每个标签若各自 `addLocalMonitor`，点击/滚动路径会变成 O(标签数)。
/// 这里只保留一份监视器，按 `event.window` 路由到仍存活的控制器。
enum FileListLocalEventMonitors {
    private static var headerRightClickMonitor: Any?
    private static var thumbnailScrollWheelMonitor: Any?

    private static var headerTargets: [ObjectIdentifier: WeakTableBox] = [:]
    private static var scrollTargets: [ObjectIdentifier: WeakThumbnailBox] = [:]

    // MARK: - Header right-click

    static func registerHeaderRightClick(_ controller: FileListTableController) {
        headerTargets[ObjectIdentifier(controller)] = WeakTableBox(controller)
        ensureHeaderRightClickMonitor()
    }

    static func unregisterHeaderRightClick(_ controller: FileListTableController) {
        headerTargets.removeValue(forKey: ObjectIdentifier(controller))
        pruneHeaderTargets()
        if headerTargets.isEmpty, let monitor = headerRightClickMonitor {
            NSEvent.removeMonitor(monitor)
            headerRightClickMonitor = nil
        }
    }

    private static func ensureHeaderRightClickMonitor() {
        guard headerRightClickMonitor == nil else { return }
        headerRightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
            pruneHeaderTargets()
            for box in headerTargets.values {
                guard let controller = box.value,
                      let tableView = controller.tableView,
                      let headerView = tableView.headerView,
                      event.window === headerView.window else { continue }
                let pointInHeader = headerView.convert(event.locationInWindow, from: nil)
                guard headerView.bounds.contains(pointInHeader) else { continue }
                let columnID = controller.columnID(at: pointInHeader, in: tableView)
                controller.presentHeaderMenu(for: event, clickedColumnID: columnID)
                return nil
            }
            return event
        }
    }

    private static func pruneHeaderTargets() {
        headerTargets = headerTargets.filter { $0.value.value != nil }
    }

    // MARK: - Thumbnail ⌘-scroll

    static func registerThumbnailScrollWheel(_ controller: FileListThumbnailController) {
        scrollTargets[ObjectIdentifier(controller)] = WeakThumbnailBox(controller)
        ensureThumbnailScrollWheelMonitor()
    }

    static func unregisterThumbnailScrollWheel(_ controller: FileListThumbnailController) {
        scrollTargets.removeValue(forKey: ObjectIdentifier(controller))
        pruneScrollTargets()
        if scrollTargets.isEmpty, let monitor = thumbnailScrollWheelMonitor {
            NSEvent.removeMonitor(monitor)
            thumbnailScrollWheelMonitor = nil
        }
    }

    private static func ensureThumbnailScrollWheelMonitor() {
        guard thumbnailScrollWheelMonitor == nil else { return }
        thumbnailScrollWheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            pruneScrollTargets()
            for box in scrollTargets.values {
                guard let controller = box.value else { continue }
                if controller.handleCommandScrollWheelMonitorEvent(event) {
                    return nil
                }
            }
            return event
        }
    }

    private static func pruneScrollTargets() {
        scrollTargets = scrollTargets.filter { $0.value.value != nil }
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
