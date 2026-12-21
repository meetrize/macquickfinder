import Foundation

struct AIExtractedScriptBlock: Equatable, Identifiable {
    let id: UUID
    let language: String
    let code: String

    init(id: UUID = UUID(), language: String, code: String) {
        self.id = id
        self.language = language
        self.code = code
    }

    var scriptType: SnippetScriptType {
        switch language.lowercased() {
        case "python", "python3", "py": return .python3
        case "applescript", "osascript": return .appleScript
        default: return .shell
        }
    }
}

enum AIScriptBlockExtractor {
    private static let pattern = #"```(bash|sh|zsh|shell|python|python3|py|applescript)?\s*\n([\s\S]*?)```"#

    static func extract(from markdown: String) -> [AIExtractedScriptBlock] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let ns = markdown as NSString
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { match in
            guard match.numberOfRanges >= 3,
                  let codeRange = Range(match.range(at: 2), in: markdown)
            else { return nil }
            let langRange = Range(match.range(at: 1), in: markdown)
            let language = langRange.map { String(markdown[$0]) } ?? "shell"
            let code = String(markdown[codeRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty else { return nil }
            // 跳过 meofind-actions / meofind-tools（另有专用 UI）
            if language.lowercased().contains("meofind") { return nil }
            return AIExtractedScriptBlock(language: language.isEmpty ? "shell" : language, code: code)
        }
    }
}
