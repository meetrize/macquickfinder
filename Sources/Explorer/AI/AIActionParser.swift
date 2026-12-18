import Foundation

enum AIActionParser {
    private static let fenceHeader = "```meofind-actions"

    /// 从助手回复中提取 `meofind-actions` 操作建议。
    /// 兼容：JSON 数组、单对象、多个对象并列（NDJSON / Extra data）、`{"actions":[...]}`。
    /// 兼容：DeepSeek DSML 工具调用泄漏（先归一成围栏）。
    /// 用括号深度扫描截取 JSON，避免 `content` 里的 ``` 提前截断围栏。
    static func parseSuggestions(from markdown: String) -> [AIFileActionSuggestion] {
        let markdown = AIActionDSMLNormalizer.normalize(markdown)
        var results: [AIFileActionSuggestion] = []
        var searchStart = markdown.startIndex

        while searchStart < markdown.endIndex {
            guard let headerRange = markdown.range(
                of: fenceHeader,
                options: [.caseInsensitive],
                range: searchStart..<markdown.endIndex
            ) else { break }

            var bodyStart = headerRange.upperBound
            // 跳过可选语言后缀空白与换行：```meofind-actions\n
            while bodyStart < markdown.endIndex {
                let ch = markdown[bodyStart]
                if ch == "\n" {
                    bodyStart = markdown.index(after: bodyStart)
                    break
                }
                if ch.isWhitespace || ch == "\r" {
                    bodyStart = markdown.index(after: bodyStart)
                    continue
                }
                break
            }

            let decoded = decodeActions(from: markdown, start: bodyStart)
            results.append(contentsOf: decoded.suggestions)
            searchStart = decoded.nextIndex
        }

        // 无围栏时：若整段看起来就是 actions JSON，也尝试解析（模型偶发漏写 fence）。
        if results.isEmpty {
            let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
                results = decodeActions(trimmed)
            }
        }
        return results
    }

    static func decodeActions(_ jsonText: String) -> [AIFileActionSuggestion] {
        let trimmed = jsonText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return decodeActions(from: trimmed, start: trimmed.startIndex).suggestions
    }

    // MARK: - JSON value scanning

    private struct DecodeCursor {
        var suggestions: [AIFileActionSuggestion]
        var nextIndex: String.Index
    }

    private static func decodeActions(from text: String, start: String.Index) -> DecodeCursor {
        var index = start
        var items: [[String: Any]] = []

        while index < text.endIndex {
            index = skipWhitespaceAndNoise(in: text, from: index)
            guard index < text.endIndex else { break }

            // 围栏结束或明显非 JSON
            if text[index...].hasPrefix("```") { break }
            let ch = text[index]
            guard ch == "{" || ch == "[" else { break }

            guard let end = endIndexOfJSONValue(in: text, from: index) else { break }
            let slice = String(text[index..<end])
            index = end

            guard let data = slice.data(using: .utf8),
                  let raw = try? JSONSerialization.jsonObject(with: data)
            else { continue }

            if let array = raw as? [[String: Any]] {
                items.append(contentsOf: array)
            } else if let obj = raw as? [String: Any] {
                if let nested = obj["actions"] as? [[String: Any]] {
                    items.append(contentsOf: nested)
                } else {
                    items.append(obj)
                }
            }
        }

        return DecodeCursor(
            suggestions: items.compactMap(suggestion(from:)),
            nextIndex: index
        )
    }

    private static func suggestion(from item: [String: Any]) -> AIFileActionSuggestion? {
        let opRaw = (item["op"] as? String) ?? (item["operation"] as? String) ?? ""
        let op = AIFileActionSuggestion.Op(raw: opRaw)
        guard op != .unknown else { return nil }

        // shell: command/cmd/content；open: url/path/to
        var content = item["content"] as? String
        if content == nil || content?.isEmpty == true {
            content = (item["command"] as? String) ?? (item["cmd"] as? String)
        }
        var path = item["path"] as? String
        if path == nil || path?.isEmpty == true {
            path = item["url"] as? String
        }

        let paths = stringArray(from: item, keys: ["paths", "files", "items"])
        let tags = stringArray(from: item, keys: ["tags", "tag"])

        return AIFileActionSuggestion(
            op: op,
            from: item["from"] as? String,
            to: item["to"] as? String,
            path: path,
            content: content,
            paths: paths.isEmpty ? nil : paths,
            tags: tags.isEmpty ? nil : tags
        )
    }

    private static func stringArray(from item: [String: Any], keys: [String]) -> [String] {
        for key in keys {
            if let arr = item[key] as? [String] {
                return arr
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
            if let arr = item[key] as? [Any] {
                let strings = arr.compactMap { value -> String? in
                    if let s = value as? String {
                        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        return t.isEmpty ? nil : t
                    }
                    return nil
                }
                if !strings.isEmpty { return strings }
            }
            if let single = item[key] as? String {
                let t = single.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { return [t] }
            }
        }
        return []
    }

    /// 跳过空白；也跳过 JSON 值之间的逗号（容错 `[a] ,[b]` 之外的 `},{` 并列）。
    private static func skipWhitespaceAndNoise(in text: String, from start: String.Index) -> String.Index {
        var i = start
        while i < text.endIndex {
            let ch = text[i]
            if ch.isWhitespace || ch == "," || ch == "\u{FEFF}" {
                i = text.index(after: i)
                continue
            }
            break
        }
        return i
    }

    /// 从 `{` / `[` 起，按字符串与括号深度找到该 JSON 值的结束下标（exclusive）。
    static func endIndexOfJSONValue(in text: String, from start: String.Index) -> String.Index? {
        guard start < text.endIndex else { return nil }
        let first = text[start]
        guard first == "{" || first == "[" else { return nil }

        var i = start
        var depth = 0
        var inString = false
        var escape = false

        while i < text.endIndex {
            let ch = text[i]
            if inString {
                if escape {
                    escape = false
                } else if ch == "\\" {
                    escape = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                switch ch {
                case "\"":
                    inString = true
                case "{", "[":
                    depth += 1
                case "}", "]":
                    depth -= 1
                    if depth == 0 {
                        return text.index(after: i)
                    }
                default:
                    break
                }
            }
            i = text.index(after: i)
        }
        return nil
    }
}
