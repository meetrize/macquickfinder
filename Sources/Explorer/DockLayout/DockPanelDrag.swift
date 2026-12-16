import Foundation
import UniformTypeIdentifiers

/// 面板拖放载荷：`dock-panel|<uuid>|<kind>`，避免与 FileList 的 fileURL 冲突。
struct DockPanelDragPayload: Equatable, Sendable {
    static let prefix = "dock-panel|"
    /// 沿用 plainText，内容带前缀；不注册自定义 UTType，减少 Info.plist 依赖。
    static let readableTypes: [UTType] = [.plainText, .text]

    let instanceID: PanelInstanceID
    let kind: PanelKind

    var pasteboardString: String {
        "\(Self.prefix)\(instanceID.uuidString)|\(kind.rawValue)"
    }

    init(instanceID: PanelInstanceID, kind: PanelKind) {
        self.instanceID = instanceID
        self.kind = kind
    }

    static func parse(_ raw: String) -> DockPanelDragPayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(prefix) {
            let body = String(trimmed.dropFirst(prefix.count))
            let parts = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let id = UUID(uuidString: String(parts[0])),
                  let kind = PanelKind(rawValue: String(parts[1]))
            else { return nil }
            return DockPanelDragPayload(instanceID: id, kind: kind)
        }
        // 兼容 P1：仅 kind.rawValue
        if let kind = PanelKind(rawValue: trimmed),
           let id = DockStableInstanceID.singleton(for: kind) ?? (kind == .output ? DockStableInstanceID.output : nil) {
            return DockPanelDragPayload(instanceID: id, kind: kind)
        }
        return nil
    }

    static func parseItem(_ item: NSSecureCoding?) -> DockPanelDragPayload? {
        let raw: String?
        if let data = item as? Data {
            raw = String(data: data, encoding: .utf8)
        } else if let string = item as? String {
            raw = string
        } else if let ns = item as? NSString {
            raw = ns as String
        } else {
            raw = nil
        }
        guard let raw else { return nil }
        return parse(raw)
    }

    func makeItemProvider() -> NSItemProvider {
        NSItemProvider(object: pasteboardString as NSString)
    }
}

/// 落点意图（UI → Resolver）。
enum DockDropTarget: Equatable, Sendable {
    /// 右侧标签：插到 `before` 之前；`before == nil` 表示追加到末尾。
    case trailingTab(before: PanelInstanceID?)
    /// 右侧区域空白（stack 体 / tabs 内容区）。
    case trailingRegion
    /// 底部标签。
    case bottomTab(columnID: DockColumnID?, before: PanelInstanceID?)
    /// 底部列或整区。
    case bottomRegion(columnID: DockColumnID?)
}

enum DockDropSnapReason: String, Equatable, Sendable {
    case trailingColumnsForbidden
    case bottomStackForbidden
    case outputForcesTrailingTabs
}

enum DockDropRejectReason: String, Equatable, Sendable {
    case sameSlot
    case unknownInstance
    case invalidTarget
}

enum DockDropAction: Equatable, Sendable {
    case reorderTrailing(orderedIDs: [PanelInstanceID])
    case reorderBottom(columnID: DockColumnID?, orderedIDs: [PanelInstanceID])
    case moveToTrailing(id: PanelInstanceID, before: PanelInstanceID?)
    case moveToBottom(id: PanelInstanceID, columnID: DockColumnID?, before: PanelInstanceID?)
}

enum DockDropResolution: Equatable, Sendable {
    case accept(DockDropAction)
    case snap(DockDropAction, DockDropSnapReason)
    case reject(DockDropRejectReason)
}

/// 纯函数：根据当前布局决定接受 / 吸附 / 拒绝。
enum DockDropResolver {
    static func resolve(
        dragging: DockPanelDragPayload,
        sourceRegion: DockRegionID?,
        target: DockDropTarget,
        trailingHostMode: PanelHostMode,
        bottomHostMode: PanelHostMode,
        trailingIDs: [PanelInstanceID],
        bottomIDs: [PanelInstanceID],
        bottomColumnIDs: [DockColumnID: [PanelInstanceID]]
    ) -> DockDropResolution {
        let id = dragging.instanceID

        switch target {
        case .trailingTab(let before):
            if sourceRegion == .trailing, trailingIDs.contains(id) {
                let next = reordered(trailingIDs, moving: id, before: before)
                if next == trailingIDs { return .reject(.sameSlot) }
                return .accept(.reorderTrailing(orderedIDs: next))
            }
            let action = DockDropAction.moveToTrailing(id: id, before: before)
            if dragging.kind.forcesTrailingTabs, trailingHostMode != .tabs {
                return .snap(action, .outputForcesTrailingTabs)
            }
            return .accept(action)

        case .trailingRegion:
            if sourceRegion == .trailing, trailingIDs.contains(id) {
                return .reject(.sameSlot)
            }
            let action = DockDropAction.moveToTrailing(id: id, before: nil)
            if dragging.kind.forcesTrailingTabs, trailingHostMode != .tabs {
                return .snap(action, .outputForcesTrailingTabs)
            }
            return .accept(action)

        case .bottomTab(let columnID, let before):
            if sourceRegion == .bottom {
                if let columnID, let columnIDs = bottomColumnIDs[columnID], columnIDs.contains(id) {
                    let next = reordered(columnIDs, moving: id, before: before)
                    if next == columnIDs { return .reject(.sameSlot) }
                    return .accept(.reorderBottom(columnID: columnID, orderedIDs: next))
                }
                if columnID == nil, bottomHostMode != .columns, bottomIDs.contains(id) {
                    let next = reordered(bottomIDs, moving: id, before: before)
                    if next == bottomIDs { return .reject(.sameSlot) }
                    return .accept(.reorderBottom(columnID: nil, orderedIDs: next))
                }
            }
            return .accept(.moveToBottom(id: id, columnID: columnID, before: before))

        case .bottomRegion(let columnID):
            if sourceRegion == .bottom {
                if let columnID, let columnIDs = bottomColumnIDs[columnID], columnIDs.contains(id) {
                    return .reject(.sameSlot)
                }
                if columnID == nil, bottomHostMode != .columns, bottomIDs.contains(id) {
                    return .reject(.sameSlot)
                }
            }
            return .accept(.moveToBottom(id: id, columnID: columnID, before: nil))
        }
    }

    private static func reordered(
        _ ids: [PanelInstanceID],
        moving id: PanelInstanceID,
        before: PanelInstanceID?
    ) -> [PanelInstanceID] {
        var next = ids.filter { $0 != id }
        if let before, let idx = next.firstIndex(of: before) {
            next.insert(id, at: idx)
        } else {
            next.append(id)
        }
        return next
    }
}
