import AppKit
import SwiftUI

/// AI 对话气泡 Markdown 渲染：解析 `PresentationIntent` 并铺块级视图（含 GFM 表格）。
struct AIMarkdownView: View {
    let markdown: String

    @State private var blocks: [AIMarkdownBlock] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { blocks = AIMarkdownParser.parse(markdown) }
        .onChange(of: markdown) { newValue in
            blocks = AIMarkdownParser.parse(newValue)
        }
    }

    @ViewBuilder
    private func blockView(_ block: AIMarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let content):
            Text(content)
                .font(headingFont(level))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let content):
            Text(content)
                .font(.system(size: 12))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .listItem(let ordered, let ordinal, let content):
            HStack(alignment: .top, spacing: 6) {
                Text(ordered ? "\(ordinal)." : "•")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, alignment: .trailing)
                Text(content)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .codeBlock(_, let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
        case .quote(let content):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.accentColor.opacity(0.55))
                    .frame(width: 3)
                Text(content)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .thematicBreak:
            Divider()
                .padding(.vertical, 2)
        case .table(let table):
            AIMarkdownTableView(table: table)
        case .fallback(let content):
            Text(content)
                .font(.system(size: 12))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch max(1, min(6, level)) {
        case 1: return .system(size: 18, weight: .semibold)
        case 2: return .system(size: 16, weight: .semibold)
        case 3: return .system(size: 14, weight: .semibold)
        case 4: return .system(size: 13, weight: .semibold)
        default: return .system(size: 12, weight: .semibold)
        }
    }
}

// MARK: - Table View

private struct AIMarkdownTableView: View {
    let table: AIMarkdownTable

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                if !table.headers.isEmpty {
                    GridRow {
                        ForEach(Array(table.headers.enumerated()), id: \.offset) { _, cell in
                            cellView(cell, isHeader: true)
                        }
                    }
                    Divider()
                }
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(Array(padded(row, count: table.columnCount).enumerated()), id: \.offset) { _, cell in
                            cellView(cell, isHeader: false)
                        }
                    }
                    if rowIndex < table.rows.count - 1 {
                        Divider()
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.03))
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func cellView(_ content: AttributedString, isHeader: Bool) -> some View {
        Text(content)
            .font(.system(size: 11, weight: isHeader ? .semibold : .regular))
            .textSelection(.enabled)
            .frame(minWidth: 56, maxWidth: 280, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isHeader ? Color.primary.opacity(0.05) : Color.clear)
    }

    private func padded(_ row: [AttributedString], count: Int) -> [AttributedString] {
        if row.count >= count { return Array(row.prefix(count)) }
        return row + Array(repeating: AttributedString(""), count: count - row.count)
    }
}

// MARK: - Models

struct AIMarkdownTable: Equatable {
    var headers: [AttributedString]
    var rows: [[AttributedString]]

    var columnCount: Int {
        max(headers.count, rows.map(\.count).max() ?? 0)
    }
}

enum AIMarkdownBlock: Equatable {
    case heading(Int, AttributedString)
    case paragraph(AttributedString)
    case listItem(ordered: Bool, ordinal: Int, AttributedString)
    case codeBlock(language: String?, String)
    case quote(AttributedString)
    case thematicBreak
    case table(AIMarkdownTable)
    case fallback(AttributedString)
}

// MARK: - Parser

enum AIMarkdownParser {
    private static let parseOptions = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .full,
        failurePolicy: .returnPartiallyParsedIfPossible
    )

    static func parse(_ markdown: String) -> [AIMarkdownBlock] {
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }

        guard let attributed = try? AttributedString(markdown: markdown, options: parseOptions) else {
            return [.fallback(AttributedString(markdown))]
        }

        var groups: [RunGroup] = []
        for run in attributed.runs {
            let slice = AttributedString(attributed[run.range])
            let descriptor = BlockDescriptor(intent: run.presentationIntent)

            if let last = groups.last,
               last.descriptor.merges(with: descriptor) {
                groups[groups.count - 1].content += slice
                continue
            }

            // 同一表格的多行/多格合并到一个 group，后续再拆行列。
            if descriptor.kind == .table,
               let lastIndex = groups.indices.last,
               groups[lastIndex].descriptor.kind == .table,
               groups[lastIndex].descriptor.tableID == descriptor.tableID {
                groups[lastIndex].content += slice
                groups[lastIndex].tableRuns.append(TableRun(slice: slice, intent: run.presentationIntent))
                continue
            }

            var group = RunGroup(descriptor: descriptor, content: slice)
            if descriptor.kind == .table {
                group.tableRuns = [TableRun(slice: slice, intent: run.presentationIntent)]
            }
            groups.append(group)
        }

        let blocks = groups.compactMap { $0.asBlock() }
        return blocks.isEmpty ? [.fallback(AttributedString(markdown))] : blocks
    }
}

// MARK: - Grouping

private struct TableRun {
    var slice: AttributedString
    var intent: PresentationIntent?
}

private struct RunGroup {
    var descriptor: BlockDescriptor
    var content: AttributedString
    var tableRuns: [TableRun] = []

    func asBlock() -> AIMarkdownBlock? {
        let cleaned = AIMarkdownIntentStripping.strip(content)
        switch descriptor.kind {
        case .heading(let level):
            return .heading(level, cleaned)
        case .paragraph:
            guard !String(cleaned.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return .paragraph(cleaned)
        case .listItem(let ordered, let ordinal):
            return .listItem(ordered: ordered, ordinal: ordinal, cleaned)
        case .codeBlock(let language):
            return .codeBlock(language: language, String(cleaned.characters))
        case .quote:
            return .quote(cleaned)
        case .thematicBreak:
            return .thematicBreak
        case .table:
            return .table(Self.buildTable(from: tableRuns))
        case .plain:
            guard !String(cleaned.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return .fallback(cleaned)
        }
    }

    private static func buildTable(from runs: [TableRun]) -> AIMarkdownTable {
        var headers: [Int: AttributedString] = [:]
        var body: [Int: [Int: AttributedString]] = [:]

        for run in runs {
            let kinds = BlockDescriptor.kinds(in: run.intent)
            let isHeader = kinds.contains { if case .tableHeaderRow = $0 { return true }; return false }
            let rowIndex: Int = {
                for kind in kinds {
                    if case .tableRow(let i) = kind { return i }
                }
                return 0
            }()
            let columnIndex: Int = {
                for kind in kinds {
                    if case .tableCell(let j) = kind { return j }
                }
                return 0
            }()
            let cell = AIMarkdownIntentStripping.strip(run.slice)
            if isHeader {
                headers[columnIndex, default: AttributedString()] += cell
            } else {
                body[rowIndex, default: [:]][columnIndex, default: AttributedString()] += cell
            }
        }

        let columnCount = max(
            headers.keys.max().map { $0 + 1 } ?? 0,
            body.values.compactMap { $0.keys.max() }.max().map { $0 + 1 } ?? 0
        )
        let headerRow = (0..<columnCount).map { headers[$0] ?? AttributedString("") }
        let rows = body.keys.sorted().map { key in
            let cols = body[key] ?? [:]
            return (0..<columnCount).map { cols[$0] ?? AttributedString("") }
        }
        let hasHeader = headerRow.contains { !$0.characters.isEmpty }
        return AIMarkdownTable(headers: hasHeader ? headerRow : [], rows: rows)
    }
}

private struct BlockDescriptor: Equatable {
    enum Kind: Equatable {
        case heading(Int)
        case paragraph
        case listItem(ordered: Bool, ordinal: Int)
        case codeBlock(String?)
        case quote
        case thematicBreak
        case table
        case plain
    }

    enum IntentKind: Equatable {
        case header(Int)
        case paragraph
        case listItem(Int)
        case orderedList
        case unorderedList
        case codeBlock(String?)
        case blockQuote
        case table
        case tableHeaderRow
        case tableRow(Int)
        case tableCell(Int)
        case thematicBreak
    }

    let kind: Kind
    let identity: Int
    let tableID: Int?

    init(intent: PresentationIntent?) {
        let kinds = Self.kinds(in: intent)
        tableID = intent?.components.first(where: {
            if case .table = $0.kind { return true }
            return false
        })?.identity

        if kinds.contains(where: { if case .table = $0 { return true }; return false }) {
            kind = .table
            identity = tableID ?? -1
            return
        }
        if let level = kinds.compactMap({ kind -> Int? in
            if case .header(let level) = kind { return level }
            return nil
        }).first {
            kind = .heading(level)
            identity = Self.firstIdentity(in: intent, matching: { if case .header = $0 { return true }; return false })
            return
        }
        if kinds.contains(where: { if case .codeBlock = $0 { return true }; return false }) {
            let language = kinds.compactMap { kind -> String? in
                if case .codeBlock(let hint) = kind { return hint }
                return nil
            }.first
            kind = .codeBlock(language)
            identity = Self.firstIdentity(in: intent, matching: { if case .codeBlock = $0 { return true }; return false })
            return
        }
        if let ordinal = kinds.compactMap({ kind -> Int? in
            if case .listItem(let n) = kind { return n }
            return nil
        }).first {
            let ordered = Self.isOrdered(intent)
            kind = .listItem(ordered: ordered, ordinal: ordinal)
            identity = Self.firstIdentity(in: intent, matching: { if case .listItem = $0 { return true }; return false })
            return
        }
        if kinds.contains(.blockQuote) {
            kind = .quote
            identity = Self.firstIdentity(in: intent, matching: { if case .blockQuote = $0 { return true }; return false })
            return
        }
        if kinds.contains(.thematicBreak) {
            kind = .thematicBreak
            identity = Self.firstIdentity(in: intent, matching: { if case .thematicBreak = $0 { return true }; return false })
            return
        }
        if kinds.contains(.paragraph) {
            kind = .paragraph
            identity = Self.firstIdentity(in: intent, matching: { if case .paragraph = $0 { return true }; return false })
            return
        }
        kind = .plain
        identity = intent?.components.first?.identity ?? -1
    }

    func merges(with other: BlockDescriptor) -> Bool {
        guard kind == other.kind, identity == other.identity else { return false }
        switch kind {
        case .table, .thematicBreak:
            return false
        default:
            return true
        }
    }

    static func kinds(in intent: PresentationIntent?) -> [IntentKind] {
        guard let intent else { return [] }
        return intent.components.compactMap { component in
            switch component.kind {
            case .header(let level): return .header(level)
            case .paragraph: return .paragraph
            case .listItem(let ordinal): return .listItem(ordinal)
            case .orderedList: return .orderedList
            case .unorderedList: return .unorderedList
            case .codeBlock(let languageHint): return .codeBlock(languageHint)
            case .blockQuote: return .blockQuote
            case .table: return .table
            case .tableHeaderRow: return .tableHeaderRow
            case .tableRow(let rowIndex): return .tableRow(rowIndex)
            case .tableCell(let columnIndex): return .tableCell(columnIndex)
            case .thematicBreak: return .thematicBreak
            default: return nil
            }
        }
    }

    private static func isOrdered(_ intent: PresentationIntent?) -> Bool {
        guard let components = intent?.components else { return false }
        guard let listItemIndex = components.firstIndex(where: {
            if case .listItem = $0.kind { return true }
            return false
        }) else { return false }
        let parent = components.index(after: listItemIndex)
        guard parent < components.endIndex else { return false }
        if case .orderedList = components[parent].kind { return true }
        return false
    }

    private static func firstIdentity(
        in intent: PresentationIntent?,
        matching: (PresentationIntent.Kind) -> Bool
    ) -> Int {
        intent?.components.first(where: { matching($0.kind) })?.identity ?? -1
    }
}

private enum AIMarkdownIntentStripping {
    static func strip(_ value: AttributedString) -> AttributedString {
        var copy = value
        for run in copy.runs {
            copy[run.range].presentationIntent = nil
        }
        return copy
    }
}
