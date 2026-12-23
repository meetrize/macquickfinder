import Foundation
import Combine

@MainActor
final class ContextMenuActionStore: ObservableObject {
    static let shared = ContextMenuActionStore()

    @Published private(set) var items: [ContextMenuActionItem] = []

    private var didLoad = false
    private let fileManager = FileManager.default

    private var storageURL: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Explorer", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("context-menu-actions.json")
    }

    private init() {}

    func ensureLoaded() {
        guard !didLoad else { return }
        load()
    }

    func load() {
        didLoad = true
        if let data = try? Data(contentsOf: storageURL),
           let file = try? JSONDecoder().decode(ContextMenuActionsFile.self, from: data) {
            items = file.items.sorted { $0.order < $1.order }
            return
        }
        items = []
        save()
    }

    func save() {
        let file = ContextMenuActionsFile(items: items)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    func item(id: UUID) -> ContextMenuActionItem? {
        items.first { $0.id == id }
    }

    @discardableResult
    func add(_ item: ContextMenuActionItem) -> ContextMenuActionItem {
        ensureLoaded()
        var next = item
        if items.contains(where: { $0.id == next.id }) {
            next.id = UUID()
        }
        next.order = (items.map(\.order).max() ?? -1) + 1
        items.append(next)
        items.sort { $0.order < $1.order }
        save()
        return next
    }

    func update(_ item: ContextMenuActionItem) {
        ensureLoaded()
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
        items.sort { $0.order < $1.order }
        save()
    }

    func delete(id: UUID) {
        ensureLoaded()
        items.removeAll { $0.id == id }
        renumberOrders()
        save()
    }

    func move(fromOffsets: IndexSet, toOffset: Int) {
        ensureLoaded()
        items.move(fromOffsets: fromOffsets, toOffset: toOffset)
        renumberOrders()
        save()
    }

    func replaceAll(_ newItems: [ContextMenuActionItem]) {
        ensureLoaded()
        items = newItems
        renumberOrders()
        save()
    }

    private func renumberOrders() {
        for index in items.indices {
            items[index].order = index
        }
    }
}
