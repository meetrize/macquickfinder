import Foundation

/// `meofind-actions` 代码块中的单条结构化操作建议。
struct AIFileActionSuggestion: Identifiable, Equatable, Sendable {
    enum Op: String, Codable, Sendable {
        case rename
        case move
        case mkdir
        case delete
        case write
        case unknown

        init(raw: String) {
            let normalized = raw.lowercased()
            switch normalized {
            case "write", "create", "create_file", "write_file":
                self = .write
            default:
                self = Op(rawValue: normalized) ?? .unknown
            }
        }
    }

    enum ApplyStatus: Equatable, Sendable {
        case pending
        case applied
        case failed(String)
        case skipped
    }

    let id: UUID
    var op: Op
    var from: String?
    var to: String?
    var path: String?
    /// `write` 操作的文件正文。
    var content: String?
    var selected: Bool
    var status: ApplyStatus

    init(
        id: UUID = UUID(),
        op: Op,
        from: String? = nil,
        to: String? = nil,
        path: String? = nil,
        content: String? = nil,
        selected: Bool = true,
        status: ApplyStatus = .pending
    ) {
        self.id = id
        self.op = op
        self.from = from
        self.to = to
        self.path = path
        self.content = content
        self.selected = selected
        self.status = status
    }

    /// 路径与参数部分（不含操作动词）。
    var targetDetail: String {
        switch op {
        case .rename:
            return "\(from ?? "?") → \(to ?? "?")"
        case .move:
            return "\(from ?? "?") → \(to ?? "?")"
        case .mkdir:
            return path ?? to ?? "?"
        case .delete:
            return path ?? from ?? "?"
        case .write:
            let target = path ?? to ?? "?"
            let bytes = content?.utf8.count ?? 0
            return "\(target) \(L10n.AI.Actions.bytesLabel(bytes))"
        case .unknown:
            return path ?? from ?? to ?? "?"
        }
    }

    /// 单行展示：状态动词在前，后跟路径（如「写入 path」/「已写入 path」）。
    var displaySummary: String {
        switch status {
        case .pending:
            return "\(L10n.AI.Actions.opLabel(op, done: false)) \(targetDetail)"
        case .applied:
            return "\(L10n.AI.Actions.opLabel(op, done: true)) \(targetDetail)"
        case .skipped:
            return "\(L10n.AI.Actions.statusSkipped) \(targetDetail)"
        case .failed(let message):
            return "\(L10n.AI.Actions.statusFailed(message)) \(targetDetail)"
        }
    }

    /// 兼容旧调用；等同 `displaySummary`。
    var summary: String { displaySummary }

    var isDestructive: Bool {
        switch op {
        case .delete, .move: return true
        case .rename, .mkdir, .write, .unknown: return false
        }
    }
}
