import Foundation

/// `meofind-actions` 代码块中的单条结构化操作建议。
struct AIFileActionSuggestion: Identifiable, Equatable, Sendable {
    enum Op: String, Codable, Sendable {
        case rename
        case move
        case mkdir
        case delete
        case unknown

        init(raw: String) {
            self = Op(rawValue: raw.lowercased()) ?? .unknown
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
    var selected: Bool
    var status: ApplyStatus

    init(
        id: UUID = UUID(),
        op: Op,
        from: String? = nil,
        to: String? = nil,
        path: String? = nil,
        selected: Bool = true,
        status: ApplyStatus = .pending
    ) {
        self.id = id
        self.op = op
        self.from = from
        self.to = to
        self.path = path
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
        case .unknown:
            return "unknown"
        }
    }

    var isDestructive: Bool {
        switch op {
        case .delete, .move: return true
        case .rename, .mkdir, .unknown: return false
        }
    }
}
