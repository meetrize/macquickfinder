import Foundation

/// `meofind-actions` 代码块中的单条结构化操作建议。
struct AIFileActionSuggestion: Identifiable, Equatable, Sendable {
    enum Op: String, Codable, Sendable {
        case rename
        case move
        case mkdir
        case delete
        case write
        /// 在 Output 面板以当前 cwd 执行 shell 命令。
        case shell
        /// HTTP(S) 在预览面板加载；本地路径走系统默认应用。
        case open
        case unknown

        init(raw: String) {
            let normalized = raw.lowercased()
            switch normalized {
            case "write", "create", "create_file", "write_file":
                self = .write
            case "shell", "run", "exec", "command", "bash", "zsh":
                self = .shell
            case "open", "open_url", "browse", "browser", "open_path":
                self = .open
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
    /// `write` 的文件正文，或 `shell` 的命令文本。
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

    /// Shell 命令文本（content / path / to 任一）。
    var shellCommand: String {
        let candidates = [content, path, to, from]
        for raw in candidates {
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }

    /// 打开目标（URL 或路径）。
    var openTarget: String {
        let candidates = [path, to, from, content]
        for raw in candidates {
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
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
        case .shell:
            let cmd = shellCommand
            if cmd.count <= 80 { return cmd.isEmpty ? "?" : cmd }
            return String(cmd.prefix(80)) + "…"
        case .open:
            return openTarget.isEmpty ? "?" : openTarget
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
        case .delete, .move, .shell: return true
        case .rename, .mkdir, .write, .open, .unknown: return false
        }
    }
}
