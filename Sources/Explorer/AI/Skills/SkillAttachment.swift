import Foundation

/// 将 Skill 正文裁剪后注入模型上下文。
enum SkillAttachment {
    static let maxInstructionChars = 6_000

    static func instructionBlock(for manifest: SkillManifest, body: String) -> String {
        let trimmed = trimBody(body)
        return """
        [MeoFind Skill: \(manifest.name) (\(manifest.id))]
        \(manifest.description)

        \(trimmed)
        """
    }

    static func trimBody(_ body: String) -> String {
        let stripped = stripFrontmatter(body).trimmingCharacters(in: .whitespacesAndNewlines)
        if stripped.count <= maxInstructionChars { return stripped }
        let idx = stripped.index(stripped.startIndex, offsetBy: maxInstructionChars)
        return String(stripped[..<idx]) + "\n…(skill truncated)"
    }

    /// 去掉 YAML frontmatter（`---` … `---`）。
    static func stripFrontmatter(_ markdown: String) -> String {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else {
            return markdown
        }
        var i = 1
        while i < lines.count {
            if lines[i].trimmingCharacters(in: .whitespaces) == "---" {
                let rest = lines[(i + 1)...].joined(separator: "\n")
                return rest
            }
            i += 1
        }
        return markdown
    }

    /// 从 SKILL.md 解析简易 frontmatter 字段。
    static func parseFrontmatter(_ markdown: String) -> [String: String] {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        var map: [String: String] = [:]
        var i = 1
        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            if let colon = line.firstIndex(of: ":") {
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !key.isEmpty {
                    map[key] = value
                }
            }
            i += 1
        }
        return map
    }
}
