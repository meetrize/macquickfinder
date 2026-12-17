import Foundation
import FileList

/// `meofind-actions` 内置操作目录（单一真相：设置页、测试、字段约定）。
enum AIActionCatalog {
    struct Entry: Identifiable, Equatable, Sendable {
        var id: String { op.rawValue }
        let op: AIFileActionSuggestion.Op
        /// JSON 字段说明（英文短词，给设置页展示）。
        let fields: String
        let aliases: [String]
        let isDestructive: Bool
        /// L10n key for one-line description.
        let summaryKey: String
    }

    static let entries: [Entry] = [
        Entry(op: .rename, fields: "from, to", aliases: [], isDestructive: false, summaryKey: "ai.actions.catalog.rename"),
        Entry(op: .move, fields: "from, to", aliases: [], isDestructive: true, summaryKey: "ai.actions.catalog.move"),
        Entry(op: .copy, fields: "from, to", aliases: ["copy_file", "cp"], isDestructive: false, summaryKey: "ai.actions.catalog.copy"),
        Entry(op: .duplicate, fields: "path | from", aliases: ["dup", "clone"], isDestructive: false, summaryKey: "ai.actions.catalog.duplicate"),
        Entry(op: .mkdir, fields: "path | to", aliases: [], isDestructive: false, summaryKey: "ai.actions.catalog.mkdir"),
        Entry(op: .trash, fields: "path | from", aliases: ["recycle"], isDestructive: true, summaryKey: "ai.actions.catalog.trash"),
        Entry(op: .delete, fields: "path | from", aliases: ["rm", "remove"], isDestructive: true, summaryKey: "ai.actions.catalog.delete"),
        Entry(op: .write, fields: "path, content", aliases: ["create", "create_file", "write_file"], isDestructive: false, summaryKey: "ai.actions.catalog.write"),
        Entry(op: .tag, fields: "path, tags[]", aliases: ["add_tag", "add_tags"], isDestructive: false, summaryKey: "ai.actions.catalog.tag"),
        Entry(op: .untag, fields: "path, tags[] (empty=clear)", aliases: ["remove_tag", "remove_tags", "clear_tags"], isDestructive: true, summaryKey: "ai.actions.catalog.untag"),
        Entry(op: .archive, fields: "paths[] | path, to?", aliases: ["compress", "zip"], isDestructive: false, summaryKey: "ai.actions.catalog.archive"),
        Entry(op: .extract, fields: "path, to?", aliases: ["unzip", "decompress", "unarchive"], isDestructive: false, summaryKey: "ai.actions.catalog.extract"),
        Entry(op: .navigate, fields: "path", aliases: ["cd", "chdir", "goto"], isDestructive: false, summaryKey: "ai.actions.catalog.navigate"),
        Entry(op: .select, fields: "paths[]", aliases: ["select_paths", "highlight"], isDestructive: false, summaryKey: "ai.actions.catalog.select"),
        Entry(op: .reveal, fields: "path | paths[]", aliases: ["reveal_in_finder", "show_in_finder"], isDestructive: false, summaryKey: "ai.actions.catalog.reveal"),
        Entry(op: .shell, fields: "command | content", aliases: ["run", "exec", "bash", "zsh"], isDestructive: true, summaryKey: "ai.actions.catalog.shell"),
        Entry(op: .open, fields: "url | path", aliases: ["open_url", "browse", "browser"], isDestructive: false, summaryKey: "ai.actions.catalog.open"),
    ]

    static var entryByOp: [AIFileActionSuggestion.Op: Entry] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.op, $0) })
    }

    /// Prompt 用短列表（逗号分隔 op 名）。
    static var supportedOpsCSV: String {
        entries.map(\.op.rawValue).joined(separator: ", ")
    }

    static func summary(for op: AIFileActionSuggestion.Op) -> String {
        guard let entry = entryByOp[op] else { return op.rawValue }
        return ModuleLocalization.localizedFromTable(entry.summaryKey, bundle: .module)
    }
}
