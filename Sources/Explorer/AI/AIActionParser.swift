import Foundation

enum AIActionParser {
    private static let fencePattern = #"```meofind-actions\s*\n([\s\S]*?)```"#

    /// 从助手回复中提取 `meofind-actions` JSON 数组。
    static func parseSuggestions(from markdown: String) -> [AIFileActionSuggestion] {
        guard let regex = try? NSRegularExpression(pattern: fencePattern, options: []) else {
            return []
        }
        let ns = markdown as NSString
        let matches = regex.matches(in: markdown, options: [], range: NSRange(location: 0, length: ns.length))
        var results: [AIFileActionSuggestion] = []
        for match in matches {
            guard match.numberOfRanges >= 2,
                  let range = Range(match.range(at: 1), in: markdown)
            else { continue }
            let jsonText = String(markdown[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            results.append(contentsOf: decodeActions(jsonText))
        }
        return results
    }

    static func decodeActions(_ jsonText: String) -> [AIFileActionSuggestion] {
        guard let data = jsonText.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data)
        else { return [] }

        let items: [[String: Any]]
        if let array = raw as? [[String: Any]] {
            items = array
        } else if let obj = raw as? [String: Any], let array = obj["actions"] as? [[String: Any]] {
            items = array
        } else {
            return []
        }

        return items.compactMap { item in
            let opRaw = (item["op"] as? String) ?? (item["operation"] as? String) ?? ""
            let op = AIFileActionSuggestion.Op(raw: opRaw)
            guard op != .unknown else { return nil }
            return AIFileActionSuggestion(
                op: op,
                from: item["from"] as? String,
                to: item["to"] as? String,
                path: item["path"] as? String,
                content: item["content"] as? String
            )
        }
    }
}
