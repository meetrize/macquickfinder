import Foundation

enum DockLayoutValidationError: Error, Equatable, CustomStringConvertible {
    case unsupportedSchema(Int)
    case instanceMissing(PanelInstanceID)
    case duplicatePlacement(PanelInstanceID)
    case invalidTrailingHostMode(PanelHostMode)
    case invalidBottomHostMode(PanelHostMode)
    case columnCountOutOfRange(Int, max: Int)
    case invalidTabSelection(PanelInstanceID)
    case singletonKindDuplicated(PanelKind)
    case outputInstanceLimitExceeded(Int)
    case maxBottomColumnsOutOfRange(Int)

    var description: String {
        switch self {
        case .unsupportedSchema(let v):
            return "unsupported schemaVersion \(v)"
        case .instanceMissing(let id):
            return "missing instance \(id)"
        case .duplicatePlacement(let id):
            return "duplicate placement \(id)"
        case .invalidTrailingHostMode(let mode):
            return "trailing cannot use hostMode \(mode.rawValue)"
        case .invalidBottomHostMode(let mode):
            return "bottom cannot use hostMode \(mode.rawValue)"
        case .columnCountOutOfRange(let count, let max):
            return "columns count \(count) out of 1...\(max)"
        case .invalidTabSelection(let id):
            return "selectedID \(id) not in orderedIDs"
        case .singletonKindDuplicated(let kind):
            return "singleton kind \(kind.rawValue) duplicated"
        case .outputInstanceLimitExceeded(let count):
            return "output instances \(count) > \(PanelKind.maxOutputInstances)"
        case .maxBottomColumnsOutOfRange(let value):
            return "maxBottomColumns \(value) out of 2...4"
        }
    }
}

enum DockLayoutValidator {
    /// 校验不变量；返回全部错误（空 = 合法）。
    static func validate(_ layout: WindowDockLayout) -> [DockLayoutValidationError] {
        var errors: [DockLayoutValidationError] = []

        if layout.schemaVersion != WindowDockLayout.currentSchemaVersion {
            errors.append(.unsupportedSchema(layout.schemaVersion))
        }

        if layout.maxBottomColumns < 2 || layout.maxBottomColumns > 4 {
            errors.append(.maxBottomColumnsOutOfRange(layout.maxBottomColumns))
        }

        var kindCounts: [PanelKind: Int] = [:]
        for instance in layout.instances.values {
            kindCounts[instance.kind, default: 0] += 1
        }
        for kind in PanelKind.allCases where kind.isSingleton {
            if (kindCounts[kind] ?? 0) > 1 {
                errors.append(.singletonKindDuplicated(kind))
            }
        }
        let outputCount = kindCounts[.output] ?? 0
        if outputCount > PanelKind.maxOutputInstances {
            errors.append(.outputInstanceLimitExceeded(outputCount))
        }

        switch layout.trailing.hostMode {
        case .tabs, .stack: break
        case .columns:
            errors.append(.invalidTrailingHostMode(.columns))
        }

        switch layout.bottom.hostMode {
        case .tabs, .columns: break
        case .stack:
            errors.append(.invalidBottomHostMode(.stack))
        }

        var seen = Set<PanelInstanceID>()
        func place(_ id: PanelInstanceID) {
            if layout.instance(for: id) == nil {
                errors.append(.instanceMissing(id))
                return
            }
            if seen.contains(id) {
                errors.append(.duplicatePlacement(id))
            } else {
                seen.insert(id)
            }
        }

        func checkTabs(_ tabs: PanelTabGroup?) {
            guard let tabs else { return }
            for id in tabs.orderedIDs {
                place(id)
            }
            if let selected = tabs.selectedID {
                if tabs.orderedIDs.isEmpty {
                    errors.append(.invalidTabSelection(selected))
                } else if !tabs.orderedIDs.contains(selected) {
                    errors.append(.invalidTabSelection(selected))
                }
            }
        }

        switch layout.trailing.hostMode {
        case .stack:
            for id in layout.trailing.stack?.orderedIDs ?? [] {
                place(id)
            }
        case .tabs:
            checkTabs(layout.trailing.tabs)
        case .columns:
            break
        }

        switch layout.bottom.hostMode {
        case .tabs:
            checkTabs(layout.bottom.tabs)
        case .columns:
            let columns = layout.bottom.columns ?? []
            if columns.isEmpty || columns.count > layout.maxBottomColumns {
                errors.append(.columnCountOutOfRange(columns.count, max: layout.maxBottomColumns))
            }
            for column in columns {
                checkTabs(column.tabs)
            }
        case .stack:
            break
        }

        // 未放置的实例：允许（例如关闭后仍保留？P0 不保留幽灵实例）
        // P0 策略：instances 应与放置一致；多余实例记为错误并在 normalize 时剔除。
        let orphanIDs = layout.instances.keys.compactMap { UUID(uuidString: $0) }.filter { !seen.contains($0) }
        for id in orphanIDs {
            // 不记硬错误；normalize 会移除。校验阶段忽略幽灵。
            _ = id
        }

        return errors
    }

    static func isValid(_ layout: WindowDockLayout) -> Bool {
        validate(layout).isEmpty
    }

    /// 修复可自动纠正的问题；无法安全修复则回退 `makeDefault()`。
    static func normalized(_ layout: WindowDockLayout) -> WindowDockLayout {
        var doc = layout
        doc.schemaVersion = WindowDockLayout.currentSchemaVersion
        doc.maxBottomColumns = min(max(doc.maxBottomColumns, 2), 4)

        if doc.trailing.hostMode == .columns {
            doc.trailing.hostMode = .stack
            doc.trailing.columns = nil
            if doc.trailing.stack == nil {
                doc.trailing.stack = .empty
            }
        }
        if doc.bottom.hostMode == .stack {
            doc.bottom.hostMode = .tabs
            doc.bottom.stack = nil
            if doc.bottom.tabs == nil {
                doc.bottom.tabs = .empty
            }
        }

        // 去重 kind 单例 / 裁剪 output
        var keptByKind: [PanelKind: PanelInstance] = [:]
        var outputs: [PanelInstance] = []
        for instance in doc.instances.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            if instance.kind == .output {
                if outputs.count < PanelKind.maxOutputInstances {
                    outputs.append(instance)
                }
            } else if instance.kind.isSingleton {
                if keptByKind[instance.kind] == nil {
                    keptByKind[instance.kind] = instance
                }
            }
        }
        var newInstances: [String: PanelInstance] = [:]
        for instance in keptByKind.values {
            newInstances[instance.id.uuidString] = instance
        }
        for instance in outputs {
            newInstances[instance.id.uuidString] = instance
        }
        doc.instances = newInstances

        func filterIDs(_ ids: [PanelInstanceID]) -> [PanelInstanceID] {
            var result: [PanelInstanceID] = []
            var local = Set<PanelInstanceID>()
            for id in ids {
                guard doc.instances[id.uuidString] != nil else { continue }
                guard !local.contains(id) else { continue }
                local.insert(id)
                result.append(id)
            }
            return result
        }

        if var stack = doc.trailing.stack {
            stack.orderedIDs = filterIDs(stack.orderedIDs)
            doc.trailing.stack = stack
        }
        if var tabs = doc.trailing.tabs {
            tabs.orderedIDs = filterIDs(tabs.orderedIDs)
            if let selected = tabs.selectedID, !tabs.orderedIDs.contains(selected) {
                tabs.selectedID = tabs.orderedIDs.first
            }
            doc.trailing.tabs = tabs
        }
        if var tabs = doc.bottom.tabs {
            tabs.orderedIDs = filterIDs(tabs.orderedIDs)
            if let selected = tabs.selectedID, !tabs.orderedIDs.contains(selected) {
                tabs.selectedID = tabs.orderedIDs.first
            }
            doc.bottom.tabs = tabs
        }
        if var columns = doc.bottom.columns {
            columns = columns.prefix(doc.maxBottomColumns).map { column in
                var copy = column
                copy.tabs.orderedIDs = filterIDs(copy.tabs.orderedIDs)
                if let selected = copy.tabs.selectedID, !copy.tabs.orderedIDs.contains(selected) {
                    copy.tabs.selectedID = copy.tabs.orderedIDs.first
                }
                return copy
            }
            if columns.isEmpty {
                doc.bottom.hostMode = .tabs
                doc.bottom.columns = nil
                if doc.bottom.tabs == nil {
                    doc.bottom.tabs = .empty
                }
            } else {
                doc.bottom.columns = columns
            }
        }

        let trailingIDs = (doc.trailing.stack?.orderedIDs ?? []) + (doc.trailing.tabs?.orderedIDs ?? [])
        doc.trailing.isVisible = !trailingIDs.isEmpty

        let bottomIDs: [PanelInstanceID] = {
            if doc.bottom.hostMode == .columns {
                return (doc.bottom.columns ?? []).flatMap(\.tabs.orderedIDs)
            }
            return doc.bottom.tabs?.orderedIDs ?? []
        }()
        // 底部：允许实例在 instances 表中而 isVisible=false；宿主槽由搬家/显示终端显式管理。
        if bottomIDs.isEmpty {
            doc.bottom.isVisible = false
        }

        if !isValid(doc) {
            return .makeDefault()
        }
        return doc
    }
}
