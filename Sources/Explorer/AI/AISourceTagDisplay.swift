import Foundation

/// `sourceTag` → 历史列表/工具栏徽标文案。
enum AISourceTagDisplay {
    static func label(for tag: String) -> String {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "interactive" {
            return L10n.AI.History.sourceInteractive
        }
        if trimmed.hasPrefix("snippet:") {
            let name = String(trimmed.dropFirst("snippet:".count))
            if name.isEmpty {
                return L10n.AI.History.sourceSnippetGeneric
            }
            return L10n.AI.History.sourceSnippet(name)
        }
        if trimmed.contains("fallback") {
            return L10n.AI.History.sourceCLIFallback
        }
        if trimmed.hasPrefix("cli") {
            return L10n.AI.History.sourceCLI
        }
        return trimmed
    }

    static func systemImage(for tag: String) -> String {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("snippet:") { return "puzzlepiece.extension" }
        if trimmed.contains("fallback") { return "antenna.radiowaves.left.and.right" }
        if trimmed.hasPrefix("cli") { return "terminal" }
        return "bubble.left.and.bubble.right"
    }
}
