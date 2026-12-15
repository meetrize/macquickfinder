import Combine
import FileList
import Foundation

/// 目录大小与子项数量的主线程覆盖层（单一 ObservableObject，供列表/缩略图/预览共用）。
@MainActor
final class DirectoryMetadataOverlay: ObservableObject {
    static let shared = DirectoryMetadataOverlay()

    /// 已计算文件夹大小的粘性上限；超出时淘汰最旧条目，避免跨目录导航无限增长。
    static let maxStickySizeEntries = 200

    @Published private(set) var sizes: [String: Int64] = [:]
    @Published private(set) var lowerBoundPaths: Set<String> = []
    @Published private(set) var counts: [String: Int] = [:]
    /// 大小列 / 缩略图尺寸角标刷新世代。
    @Published private(set) var sizeRevision: UInt = 0
    /// 子项数量角标刷新世代。
    @Published private(set) var countRevision: UInt = 0

    private(set) var sizeSessionGeneration: UInt = 0
    private(set) var countSessionGeneration: UInt = 0

    /// 粘性大小写入顺序（旧→新），用于超限淘汰；与 `sizes` 同步维护。
    private var sizeInsertOrder: [String] = []

    private var sizeRevisionHandlers: [UUID: (UInt) -> Void] = [:]
    private var countRevisionHandlers: [UUID: (UInt) -> Void] = [:]

    private init() {}

    /// 路径切换等场景：推进会话世代并清空子项数量；**保留**已计算的文件夹大小，
    /// 以便删除兄弟项 / 刷新 / 进出子目录后仍显示上次结果，直至主动重新计算。
    func beginSession(generation: UInt) {
        sizeSessionGeneration = generation
        countSessionGeneration = generation
        clearCounts()
    }

    /// 关闭「自动计算目录大小」等场景：仅推进大小会话世代，保留已显示的粘性大小与子项数量。
    func beginSizeSession(generation: UInt) {
        sizeSessionGeneration = generation
        countSessionGeneration = generation
    }

    func apply(path: String, result: DirectorySizeComputeResult, generation: UInt) {
        guard generation == sizeSessionGeneration else { return }
        switch result {
        case .complete(let size):
            lowerBoundPaths.remove(path)
            storeSize(path: path, size: size)
        case .lowerBound(let size):
            lowerBoundPaths.insert(path)
            storeSize(path: path, size: size)
        }
        sizeRevision &+= 1
        notifySizeRevisionHandlers()
    }

    func apply(path: String, count: Int, generation: UInt) {
        guard generation == countSessionGeneration else { return }
        counts[path] = count
        countRevision &+= 1
        notifyCountRevisionHandlers()
    }

    @discardableResult
    func addSizeRevisionHandler(_ handler: @escaping (UInt) -> Void) -> UUID {
        let id = UUID()
        sizeRevisionHandlers[id] = handler
        handler(sizeRevision)
        return id
    }

    func removeSizeRevisionHandler(_ id: UUID) {
        sizeRevisionHandlers.removeValue(forKey: id)
    }

    @discardableResult
    func addCountRevisionHandler(_ handler: @escaping (UInt) -> Void) -> UUID {
        let id = UUID()
        countRevisionHandlers[id] = handler
        handler(countRevision)
        return id
    }

    func removeCountRevisionHandler(_ id: UUID) {
        countRevisionHandlers.removeValue(forKey: id)
    }

    private func notifySizeRevisionHandlers() {
        let revision = sizeRevision
        for handler in sizeRevisionHandlers.values {
            handler(revision)
        }
    }

    private func notifyCountRevisionHandlers() {
        let revision = countRevision
        for handler in countRevisionHandlers.values {
            handler(revision)
        }
    }

    func removeSizes(paths: [String]) {
        guard !paths.isEmpty else { return }
        var changed = false
        for path in paths {
            if sizes.removeValue(forKey: path) != nil { changed = true }
            if lowerBoundPaths.remove(path) != nil { changed = true }
            sizeInsertOrder.removeAll { $0 == path }
        }
        if changed {
            sizeRevision &+= 1
            notifySizeRevisionHandlers()
        }
    }

    func removeCounts(paths: [String]) {
        guard !paths.isEmpty else { return }
        var changed = false
        for path in paths {
            if counts.removeValue(forKey: path) != nil { changed = true }
        }
        if changed {
            countRevision &+= 1
            notifyCountRevisionHandlers()
        }
    }

    func sizeDisplay(for path: String) -> DirectorySizeDisplayInfo {
        guard let size = sizes[path] else {
            return .unknown
        }
        let formatted = FileItemFormatters.formatSize(size)
        if lowerBoundPaths.contains(path) {
            return DirectorySizeDisplayInfo(sortableSize: size, text: "≥\(formatted)")
        }
        return DirectorySizeDisplayInfo(sortableSize: size, text: formatted)
    }

    func countDisplay(for path: String) -> DirectoryItemCountDisplayInfo {
        guard !FileListApplicationBundle.isBundle(path: path) else {
            return .unknown
        }
        guard let count = counts[path] else {
            return .unknown
        }
        return .formatted(count)
    }

    private func storeSize(path: String, size: Int64) {
        if sizes[path] == nil {
            sizeInsertOrder.append(path)
        }
        sizes[path] = size
        trimSizesIfNeeded()
    }

    private func trimSizesIfNeeded() {
        while sizes.count > Self.maxStickySizeEntries, let oldest = sizeInsertOrder.first {
            sizeInsertOrder.removeFirst()
            sizes.removeValue(forKey: oldest)
            lowerBoundPaths.remove(oldest)
        }
    }

    private func clearCounts() {
        counts.removeAll()
        countRevision = 0
    }
}
