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

    var summary: String {
        switch op {
        case .rename:
            return "rename \(from ?? "?") → \(to ?? "?")"
        case .move:
            return "move \(from ?? "?") → \(to ?? "?")"
        case .mkdir:
            return "mkdir \(path ?? to ?? "?")"
        case .delete:
            return "delete \(path ?? from ?? "?")"
        case .write:
            let target = path ?? to ?? "?"
            let bytes = content?.utf8.count ?? 0
            return "write \(target) (\(bytes) bytes)"
        case .unknown:
            return "unknown"
        }
    }

    var isDestructive: Bool {
        switch op {
        case .delete, .move: return true
        case .rename, .mkdir, .write, .unknown: return false
        }
    }
}
