import Foundation

/// 从 `SKILL.md` frontmatter / 触发词块提取可检索元数据（安装与索引用）。
enum SkillFrontmatter {
    struct Parsed: Equatable, Sendable {
        var name: String?
        var description: String?
        var version: String?
        var category: String?
        var tags: [String]
        var triggers: [String]

        init(
            name: String? = nil,
            description: String? = nil,
            version: String? = nil,
            category: String? = nil,
            tags: [String] = [],
            triggers: [String] = []
        ) {
            self.name = name
            self.description = description
            self.version = version
            self.category = category
            self.tags = tags
            self.triggers = triggers
        }
    }

    static func parse(_ markdown: String) -> Parsed {
        guard let fm = extractFrontmatterBlock(markdown) else {
            return Parsed()
        }
        let scalars = SkillAttachment.parseFrontmatter(markdown)
        var result = Parsed(
            name: firstNonEmpty(
                scalars["display_name"],
                scalars["display_name_zh"],
                scalars["name"]
            ),
            description: firstNonEmpty(
                blockScalar(named: "description_zh", in: fm),
                blockScalar(named: "description", in: fm),
                scalars["description_zh"],
                scalars["description"],
                scalars["description_en"]
            ),
            version: scalars["version"],
            category: scalars["category"],
            tags: [],
            triggers: []
        )

        var tags = list(named: "tags", in: fm)
        if tags.isEmpty, let raw = scalars["tags"] {
            tags = splitCSV(raw)
        }
        result.tags = uniquePreserveOrder(tags)

        // auto_trigger.keywords: [...] 或 keywords: [...]
        var triggers = bracketList(after: "keywords:", in: fm)
        if triggers.isEmpty {
            triggers = list(named: "keywords", in: fm)
        }
        if triggers.isEmpty {
            triggers = list(named: "triggers", in: fm)
        }
        // 正文里「何时触发」附近的中文词也有价值；优先 frontmatter。
        result.triggers = uniquePreserveOrder(triggers)

        if result.tags.isEmpty {
            result.tags = Array(result.triggers.prefix(12))
        }
        return result
    }

    /// 用 SKILL.md 回填空字段的 manifest。
    static func enrich(_ manifest: SkillManifest, markdown: String) -> SkillManifest {
        let parsed = parse(markdown)
        var m = manifest
        if m.name.isEmpty || m.name == m.id || m.name == m.slug {
            if let name = parsed.name, !name.isEmpty { m.name = name }
        }
        if m.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let description = parsed.description, !description.isEmpty {
                m.description = collapseWhitespace(description)
            }
        }
        if m.tags.isEmpty, !parsed.tags.isEmpty {
            m.tags = parsed.tags
        }
        if m.triggers.isEmpty, !parsed.triggers.isEmpty {
            m.triggers = parsed.triggers
        }
        if m.category == "skillhub" || m.category.isEmpty, let category = parsed.category, !category.isEmpty {
            m.category = category
        }
        if (m.version == "0.0.0" || m.version.isEmpty), let version = parsed.version, !version.isEmpty {
            m.version = version
        }
        // 仍无描述时，从正文首段兜底
        if m.description.isEmpty {
            let body = SkillAttachment.stripFrontmatter(markdown)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                m.description = String(body.prefix(220))
                    .replacingOccurrences(of: "\n", with: " ")
            }
        }
        return m
    }

    // MARK: - Helpers

    private static func extractFrontmatterBlock(_ markdown: String) -> String? {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        var i = 1
        var block: [String] = []
        while i < lines.count {
            if lines[i].trimmingCharacters(in: .whitespaces) == "---" {
                return block.joined(separator: "\n")
            }
            block.append(lines[i])
            i += 1
        }
        return nil
    }

    /// 解析 `key: |` 多行块。
    private static func blockScalar(named key: String, in frontmatter: String) -> String? {
        let lines = frontmatter.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let start = lines.firstIndex(where: {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("\(key):") && (t.hasSuffix("|") || t.hasSuffix("|-") || t.hasSuffix(">+"))
        }) else { return nil }

        var collected: [String] = []
        var i = start + 1
        while i < lines.count {
            let line = lines[i]
            // 同级或更外层键结束
            if !line.isEmpty,
               !line.hasPrefix(" "),
               !line.hasPrefix("\t"),
               line.contains(":") {
                break
            }
            collected.append(line.trimmingCharacters(in: .whitespaces))
            i += 1
        }
        let text = collected.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func list(named key: String, in frontmatter: String) -> [String] {
        let lines = frontmatter.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let start = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(key):")
        }) else { return [] }

        let header = lines[start].trimmingCharacters(in: .whitespaces)
        if let bracket = header.range(of: "[") {
            return parseBracketList(String(header[bracket.lowerBound...]))
        }

        var items: [String] = []
        var i = start + 1
        while i < lines.count {
            let raw = lines[i]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") {
                let value = trimmed.dropFirst(2)
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !value.isEmpty { items.append(value) }
                i += 1
                continue
            }
            if !trimmed.isEmpty, !raw.hasPrefix(" "), !raw.hasPrefix("\t") {
                break
            }
            i += 1
        }
        return items
    }

    private static func bracketList(after marker: String, in frontmatter: String) -> [String] {
        guard let range = frontmatter.range(of: marker) else { return [] }
        let after = String(frontmatter[range.upperBound...])
        guard let open = after.firstIndex(of: "[") else { return [] }
        // 可能跨多行：取到配对 ]
        var depth = 0
        var end: String.Index?
        var i = open
        while i < after.endIndex {
            let ch = after[i]
            if ch == "[" { depth += 1 }
            if ch == "]" {
                depth -= 1
                if depth == 0 {
                    end = i
                    break
                }
            }
            i = after.index(after: i)
        }
        guard let end else { return [] }
        let slice = String(after[open...end])
        return parseBracketList(slice)
    }

    private static func parseBracketList(_ raw: String) -> [String] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("[") { s.removeFirst() }
        if s.hasSuffix("]") { s.removeLast() }
        return s
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
            .filter { !$0.isEmpty }
    }

    private static func splitCSV(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'[]")) }
            .filter { !$0.isEmpty }
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func uniquePreserveOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            let key = item.lowercased()
            if seen.insert(key).inserted {
                out.append(item)
            }
        }
        return out
    }
}
