import Foundation

/// `meofind-actions` 代码块中的单条结构化操作建议。
struct AIFileActionSuggestion: Identifiable, Equatable, Sendable {
    enum Op: String, Codable, Sendable, CaseIterable {
        case rename
        case move
        case copy
        case duplicate
        case mkdir
        case delete
        case trash
        case write
        case tag
        case untag
        case archive
        case extract
        case navigate
        case select
        case reveal
        /// 在 Output 面板以当前 cwd 执行 shell 命令。
        case shell
        /// HTTP(S) 在预览面板加载；本地路径走系统默认应用。
        case open
        case unknown

        init(raw: String) {
            let normalized = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            switch normalized {
            case "write", "create", "create_file", "write_file":
                self = .write
            case "shell", "run", "exec", "command", "bash", "zsh":
                self = .shell
            case "open", "open_url", "browse", "browser", "open_path":
                self = .open
            case "copy", "copy_file", "cp":
                self = .copy
            case "duplicate", "dup", "clone":
                self = .duplicate
            case "trash", "recycle":
                self = .trash
            case "delete", "rm", "remove":
                self = .delete
            case "tag", "add_tag", "add_tags":
                self = .tag
            case "untag", "remove_tag", "remove_tags", "clear_tags":
                self = .untag
            case "archive", "compress", "zip":
                self = .archive
            case "extract", "unzip", "decompress", "unarchive":
                self = .extract
            case "navigate", "cd", "chdir", "goto":
                self = .navigate
            case "select", "select_paths", "highlight":
                self = .select
            case "reveal", "reveal_in_finder", "show_in_finder":
                self = .reveal
            default:
                self = Op(rawValue: normalized) ?? .unknown
            }
        }

        /// Catalog / 测试用：排除 unknown。
        static var supportedCases: [Op] {
            allCases.filter { $0 != .unknown }
        }
    }

    enum ApplyStatus: Equatable, Sendable {
        case pending
        case applied
        case failed(String)
        case skipped

        var isFailed: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    let id: UUID
    var op: Op
    var from: String?
    var to: String?
    var path: String?
    /// `write` 的文件正文，或 `shell` 的命令文本。
    var content: String?
    /// 多路径：`archive` / `select` / `reveal` 等。
    var paths: [String]?
    /// Finder 标签：`tag` / `untag`。
    var tags: [String]?
    var selected: Bool
    var status: ApplyStatus

    init(
        id: UUID = UUID(),
        op: Op,
        from: String? = nil,
        to: String? = nil,
        path: String? = nil,
        content: String? = nil,
        paths: [String]? = nil,
        tags: [String]? = nil,
        selected: Bool = true,
        status: ApplyStatus = .pending
    ) {
        self.id = id
        self.op = op
        self.from = from
        self.to = to
        self.path = path
        self.content = content
        self.paths = paths
        self.tags = tags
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

    /// 解析后的路径列表（`paths` 优先，否则单 path/from）。
    var resolvedPaths: [String] {
        if let paths, !paths.isEmpty {
            return paths.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let singles = [path, from, to].compactMap { raw -> String? in
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        return singles
    }

    /// 路径与参数部分（不含操作动词）。
    var targetDetail: String {
        switch op {
        case .rename, .move, .copy:
            return "\(from ?? "?") → \(to ?? "?")"
        case .duplicate:
            return path ?? from ?? "?"
        case .mkdir, .navigate:
            return path ?? to ?? "?"
        case .delete, .trash:
            return path ?? from ?? "?"
        case .write:
            let target = path ?? to ?? "?"
            let bytes = content?.utf8.count ?? 0
            return "\(target) \(L10n.AI.Actions.bytesLabel(bytes))"
        case .tag, .untag:
            let target = path ?? from ?? "?"
            let tagList = (tags ?? []).joined(separator: ", ")
            if tagList.isEmpty { return target }
            return "\(target) [\(tagList)]"
        case .archive:
            let sources = resolvedPaths
            let src = sources.isEmpty ? "?" : sources.joined(separator: ", ")
            if let to, !to.isEmpty { return "\(src) → \(to)" }
            return src
        case .extract:
            let archive = path ?? from ?? "?"
            if let to, !to.isEmpty { return "\(archive) → \(to)" }
            return archive
        case .select, .reveal:
            let list = resolvedPaths
            if list.isEmpty { return "?" }
            if list.count == 1 { return list[0] }
            return "\(list.count) paths"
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

    /// 状态行（不含目标 URL/路径），便于旁边单独放可点链接。
    var displayStatusLabel: String {
        switch status {
        case .pending:
            return L10n.AI.Actions.opLabel(op, done: false)
        case .applied:
            return L10n.AI.Actions.opLabel(op, done: true)
        case .skipped:
            return L10n.AI.Actions.statusSkipped
        case .failed(let message):
            return L10n.AI.Actions.statusFailed(message)
        }
    }

    /// `open` 且目标为 http(s) 时返回可点 URL。
    var clickableHTTPURL: String? {
        guard op == .open else { return nil }
        let raw = openTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = AIURLPreviewController.parseUserEnteredURL(raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url.absoluteString
    }

    /// 兼容旧调用；等同 `displaySummary`。
    var summary: String { displaySummary }

    var isDestructive: Bool {
        switch op {
        case .delete, .trash, .move, .shell, .untag:
            return true
        case .rename, .copy, .duplicate, .mkdir, .write, .tag, .archive, .extract,
             .navigate, .select, .reveal, .open, .unknown:
            return false
        }
    }
}
