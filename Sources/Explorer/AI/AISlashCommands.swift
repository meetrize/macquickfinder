import Foundation

/// 输入框 `/` 快捷指令：预置 prompt + 自动带上当前选区。
enum AISlashCommand: String, CaseIterable, Identifiable {
    case summarize
    case rename
    case translate
    case findDuplicates
    case readme

    var id: String { rawValue }

    var token: String { "/" + rawValue }

    var title: String {
        switch self {
        case .summarize: return L10n.AI.Slash.summarize
        case .rename: return L10n.AI.Slash.rename
        case .translate: return L10n.AI.Slash.translate
        case .findDuplicates: return L10n.AI.Slash.findDuplicates
        case .readme: return L10n.AI.Slash.readme
        }
    }

    static func matching(prefix: String) -> [AISlashCommand] {
        let needle = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard needle.hasPrefix("/") else { return [] }
        if needle == "/" { return Array(allCases) }
        return allCases.filter { $0.token.hasPrefix(needle) }
    }

    /// 若 draft 以完整 `/cmd` 开头（后接空白或结束），展开为完整 prompt。
    static func expandIfNeeded(_ draft: String, files: [String], cwd: String) -> String? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return nil }
        let token = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? trimmed
        guard let command = allCases.first(where: { $0.token == token.lowercased() }) else {
            return nil
        }
        let rest = trimmed.dropFirst(token.count)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return command.prompt(files: files, cwd: cwd, extra: rest)
    }

    func prompt(files: [String], cwd: String, extra: String) -> String {
        let fileList: String
        if files.isEmpty {
            fileList = L10n.AI.Slash.noSelectionHint(cwd)
        } else {
            fileList = files.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        }
        let extraBlock = extra.isEmpty ? "" : "\n\n" + extra
        switch self {
        case .summarize:
            return L10n.AI.Slash.promptSummarize(fileList) + extraBlock
        case .rename:
            return L10n.AI.Slash.promptRename(fileList) + extraBlock
        case .translate:
            return L10n.AI.Slash.promptTranslate(fileList) + extraBlock
        case .findDuplicates:
            return L10n.AI.Slash.promptFindDuplicates(fileList) + extraBlock
        case .readme:
            return L10n.AI.Slash.promptReadme(cwd, fileList) + extraBlock
        }
    }
}
