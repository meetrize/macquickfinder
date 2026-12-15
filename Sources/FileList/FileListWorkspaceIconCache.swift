import AppKit

/// 列表与缩略图共用的 `NSWorkspace` 图标缓存，避免主线程重复读取文件元数据。
///
/// LRU 用双向链表 + 字典，保证命中/淘汰均为 O(1)，避免多标签浏览后 `accessOrder` 线性扫描拖慢点击与拖拽。
public enum FileListWorkspaceIconCache {
    private final class Node {
        let path: String
        var image: NSImage
        var prev: Node?
        var next: Node?

        init(path: String, image: NSImage) {
            self.path = path
            self.image = image
        }
    }

    private static var map: [String: Node] = [:]
    private static var head: Node?
    private static var tail: Node?
    private static let lock = NSLock()
    private static let maxEntries = 120

    public static func icon(forPath path: String) -> NSImage {
        lock.lock()
        if let node = map[path] {
            moveToNewestLocked(node)
            let image = node.image
            lock.unlock()
            return image
        }
        lock.unlock()

        let image = NSWorkspace.shared.icon(forFile: path)
        lock.lock()
        if let existing = map[path] {
            existing.image = image
            moveToNewestLocked(existing)
        } else {
            let node = Node(path: path, image: image)
            map[path] = node
            appendNewestLocked(node)
            evictIfNeededLocked()
        }
        lock.unlock()
        return image
    }

    public static func clearAll() {
        lock.lock()
        map.removeAll(keepingCapacity: false)
        head = nil
        tail = nil
        lock.unlock()
    }

    // MARK: - LRU helpers (caller holds lock)

    private static func appendNewestLocked(_ node: Node) {
        node.prev = tail
        node.next = nil
        if let tail {
            tail.next = node
        } else {
            head = node
        }
        tail = node
    }

    private static func moveToNewestLocked(_ node: Node) {
        guard tail !== node else { return }
        unlinkLocked(node)
        appendNewestLocked(node)
    }

    private static func unlinkLocked(_ node: Node) {
        if let prev = node.prev {
            prev.next = node.next
        } else {
            head = node.next
        }
        if let next = node.next {
            next.prev = node.prev
        } else {
            tail = node.prev
        }
        node.prev = nil
        node.next = nil
    }

    private static func evictIfNeededLocked() {
        while map.count > maxEntries, let oldest = head {
            unlinkLocked(oldest)
            map.removeValue(forKey: oldest.path)
        }
    }
}
