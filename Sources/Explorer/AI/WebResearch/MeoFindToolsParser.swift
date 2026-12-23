import Foundation

/// 解析助手回复中的 ` ```meofind-tools ` 围栏（与 `meofind-actions` 分离）。
/// 同时兼容模型常见误用：` ```json ` / 裸 JSON / 单对象与数组。
enum MeoFindToolsParser {
    struct Call: Equatable {
        var tool: AIToolName
        var arguments: [String: Any]

        static func == (lhs: Call, rhs: Call) -> Bool {
            lhs.tool == rhs.tool
                && NSDictionary(dictionary: lhs.arguments).isEqual(to: rhs.arguments)
        }
    }

    private static let fenceHeader = "```meofind-tools"
    private static let jsonFenceHeader = "```json"
    private static let bareFenceHeader = "```"

    static func extractCalls(from content: String) -> [Call] {
        // 与 actions 相同：兼容 `<meofind-tools>…</meofind-tools>` 尖括号误用。
        let content = AIActionDSMLNormalizer.rewriteAngleBracketMeoFindTags(content)
        var calls: [Call] = []
        var consumedRanges: [Range<String.Index>] = []

        // 1) 权威围栏
        for fence in extractFencedBodies(in: content, header: fenceHeader) {
            let parsed = parseCallsPayload(fence.body)
            if !parsed.isEmpty {
                calls.append(contentsOf: parsed)
                consumedRanges.append(fence.fullRange)
            }
        }
        if !calls.isEmpty {
            return calls
        }

        // 2) ```json 中形如 tool call 的 payload
        for fence in extractFencedBodies(in: content, header: jsonFenceHeader) {
            let parsed = parseCallsPayload(fence.body)
            if !parsed.isEmpty {
                calls.append(contentsOf: parsed)
                consumedRanges.append(fence.fullRange)
            }
        }
        if !calls.isEmpty {
            return calls
        }

        // 3) 普通 ``` 代码块（无语言标记）
        for fence in extractFencedBodies(in: content, header: bareFenceHeader, skipLabeled: true) {
            let parsed = parseCallsPayload(fence.body)
            if !parsed.isEmpty {
                calls.append(contentsOf: parsed)
                consumedRanges.append(fence.fullRange)
            }
        }
        if !calls.isEmpty {
            return calls
        }

        // 4) 未闭合围栏：流式截断时仍尽量执行
        if let open = extractUnclosedToolishFence(from: content) {
            let parsed = parseCallsPayload(open)
            if !parsed.isEmpty {
                return parsed
            }
        }

        // 5) 全文中独立的 JSON 数组 / 对象（最后兜底）
        return parseLooseToolJSON(in: content)
    }

    /// 去掉工具围栏，避免 UI 展示原始工具 JSON。
    static func strippingToolFences(from content: String) -> String {
        var result = AIActionDSMLNormalizer.rewriteAngleBracketMeoFindTags(content)
        result = stripFences(in: result, header: fenceHeader, onlyIfToolish: false)
        result = stripFences(in: result, header: jsonFenceHeader, onlyIfToolish: true)
        result = stripFences(in: result, header: bareFenceHeader, onlyIfToolish: true, skipLabeled: true)
        result = stripUnclosedToolishFence(from: result)
        result = stripLooseToolJSON(from: result)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 助手已打开工具围栏（含未闭合 / 空 JSON），但 `extractCalls` 可能仍为空。
    /// 用于流结束后收口：避免 UI 永久停在「正在准备联网检索」。
    static func looksLikeToolsAttempt(_ content: String) -> Bool {
        let normalized = AIActionDSMLNormalizer.rewriteAngleBracketMeoFindTags(content)
        if normalized.range(of: fenceHeader) != nil { return true }
        if normalized.range(of: "<meofind-tools", options: .caseInsensitive) != nil { return true }
        // 未标注语言的 ``` 或 ```json 内已有可解析调用时，不算「空尝试」。
        if !extractCalls(from: normalized).isEmpty { return true }
        return false
    }

    // MARK: - Fence scan

    private struct FencedBody {
        var body: String
        var fullRange: Range<String.Index>
    }

    private static func extractFencedBodies(
        in content: String,
        header: String,
        skipLabeled: Bool = false
    ) -> [FencedBody] {
        var out: [FencedBody] = []
        var searchStart = content.startIndex
        while let range = content.range(of: header, range: searchStart..<content.endIndex) {
            // 跳过 ```meofind-tools / ```json 等带标签围栏，避免被裸 ``` 误匹配。
            if skipLabeled {
                let afterTicks = range.upperBound
                if afterTicks < content.endIndex {
                    let ch = content[afterTicks]
                    if ch.isLetter || ch == "-" || ch == "_" {
                        searchStart = afterTicks
                        continue
                    }
                }
            }

            var bodyStart = range.upperBound
            // 吃掉可选语言标签后的空白 / 换行（已在 header 内含标签的情况）
            if header == fenceHeader || header == jsonFenceHeader {
                while bodyStart < content.endIndex, content[bodyStart].isWhitespace, content[bodyStart] != "\n" {
                    bodyStart = content.index(after: bodyStart)
                }
            }
            if bodyStart < content.endIndex, content[bodyStart] == "\n" {
                bodyStart = content.index(after: bodyStart)
            }

            guard let endRange = content.range(of: "```", range: bodyStart..<content.endIndex) else {
                break
            }
            let body = String(content[bodyStart..<endRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(FencedBody(body: body, fullRange: range.lowerBound..<endRange.upperBound))
            searchStart = endRange.upperBound
        }
        return out
    }

    private static func stripFences(
        in content: String,
        header: String,
        onlyIfToolish: Bool,
        skipLabeled: Bool = false
    ) -> String {
        var result = content
        var searchStart = result.startIndex
        while let range = result.range(of: header, range: searchStart..<result.endIndex) {
            if skipLabeled {
                let afterTicks = range.upperBound
                if afterTicks < result.endIndex {
                    let ch = result[afterTicks]
                    if ch.isLetter || ch == "-" || ch == "_" {
                        searchStart = afterTicks
                        continue
                    }
                }
            }
            var bodyStart = range.upperBound
            if header == fenceHeader || header == jsonFenceHeader {
                while bodyStart < result.endIndex, result[bodyStart].isWhitespace, result[bodyStart] != "\n" {
                    bodyStart = result.index(after: bodyStart)
                }
            }
            if bodyStart < result.endIndex, result[bodyStart] == "\n" {
                bodyStart = result.index(after: bodyStart)
            }
            guard let end = result.range(of: "```", range: bodyStart..<result.endIndex) else {
                break
            }
            let body = String(result[bodyStart..<end.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if onlyIfToolish, parseCallsPayload(body).isEmpty {
                searchStart = end.upperBound
                continue
            }
            result.removeSubrange(range.lowerBound..<end.upperBound)
            searchStart = range.lowerBound
        }
        return result
    }

    private static func extractUnclosedToolishFence(from content: String) -> String? {
        let headers = [fenceHeader, jsonFenceHeader]
        for header in headers {
            guard let range = content.range(of: header) else { continue }
            var bodyStart = range.upperBound
            while bodyStart < content.endIndex, content[bodyStart].isWhitespace, content[bodyStart] != "\n" {
                bodyStart = content.index(after: bodyStart)
            }
            if bodyStart < content.endIndex, content[bodyStart] == "\n" {
                bodyStart = content.index(after: bodyStart)
            }
            // 已闭合则跳过
            if content.range(of: "```", range: bodyStart..<content.endIndex) != nil {
                continue
            }
            let body = String(content[bodyStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !parseCallsPayload(body).isEmpty {
                return body
            }
        }
        return nil
    }

    private static func stripUnclosedToolishFence(from content: String) -> String {
        let headers = [fenceHeader, jsonFenceHeader]
        for header in headers {
            guard let range = content.range(of: header) else { continue }
            var bodyStart = range.upperBound
            while bodyStart < content.endIndex, content[bodyStart].isWhitespace, content[bodyStart] != "\n" {
                bodyStart = content.index(after: bodyStart)
            }
            if bodyStart < content.endIndex, content[bodyStart] == "\n" {
                bodyStart = content.index(after: bodyStart)
            }
            if content.range(of: "```", range: bodyStart..<content.endIndex) != nil {
                continue
            }
            let body = String(content[bodyStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let shouldStrip: Bool
            if header == fenceHeader {
                // 权威围栏：无论 JSON 是否可解析，未闭合都必须剥离，否则 UI 永久转圈。
                shouldStrip = true
            } else {
                shouldStrip = !parseCallsPayload(body).isEmpty
                    || body.isEmpty
                    || body.contains("\"tool\"")
                    || body.contains("web_search")
                    || body.contains("web_fetch")
                    || body.contains("deep_research")
                    || body.contains("\"query\"")
            }
            if shouldStrip {
                var result = content
                result.removeSubrange(range.lowerBound..<content.endIndex)
                return result
            }
        }
        return content
    }

    // MARK: - Payload parse

    /// 解析单对象、数组，或多个 JSON 对象连写。
    static func parseCallsPayload(_ body: String) -> [Call] {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            if let dict = obj as? [String: Any], let call = parseCallDict(dict) {
                return [call]
            }
            if let arr = obj as? [[String: Any]] {
                return arr.compactMap(parseCallDict)
            }
            if let arr = obj as? [Any] {
                return arr.compactMap { item in
                    guard let dict = item as? [String: Any] else { return nil }
                    return parseCallDict(dict)
                }
            }
        }

        // 多个对象连写（非标准 JSON）：逐行 / 逐段尝试
        var calls: [Call] = []
        for chunk in splitJSONObjects(trimmed) {
            guard let data = chunk.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let dict = obj as? [String: Any],
                  let call = parseCallDict(dict) else { continue }
            calls.append(call)
        }
        return calls
    }

    private static func parseCallDict(_ dict: [String: Any]) -> Call? {
        let nameRaw = (dict["tool"] as? String) ?? (dict["name"] as? String) ?? ""
        // 模型常漏写 tool，只吐 `{"query":"…"}` / `{"url":"…"}`；与 meofind-actions 的 `op` 区分开。
        let tool: AIToolName
        if let named = AIToolName(rawValue: nameRaw) {
            tool = named
        } else if let inferred = inferredTool(from: dict) {
            tool = inferred
        } else {
            return nil
        }
        var args: [String: Any]
        if let a = dict["args"] as? [String: Any] {
            args = a
        } else if let a = dict["arguments"] as? [String: Any] {
            args = a
        } else {
            // 允许把顶层字段当 args（除 tool/name）
            var copy = dict
            copy.removeValue(forKey: "tool")
            copy.removeValue(forKey: "name")
            args = copy
        }
        return Call(tool: tool, arguments: normalizeArguments(tool: tool, args: args))
    }

    /// 无 `tool`/`name` 时按字段形态推断；带 `op` 的视为 meofind-actions，不抢解析。
    static func inferredTool(from dict: [String: Any]) -> AIToolName? {
        if let op = dict["op"] as? String,
           !op.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        if let op = dict["operation"] as? String,
           !op.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        if dict["url"] != nil || dict["urls"] != nil {
            return .webFetch
        }
        if let query = dict["query"] as? String,
           !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .webSearch
        }
        if dict["research_question"] != nil
            || dict["question"] != nil
            || dict["topic"] != nil {
            return .deepResearch
        }
        return nil
    }

    /// 模型常写 `{"url":"…"}` / `{"query":"…"}`，归一到 Adapter 期望的 `items`。
    static func normalizeArguments(tool: AIToolName, args: [String: Any]) -> [String: Any] {
        switch tool {
        case .webSearch:
            if args["items"] != nil { return args }
            if let query = args["query"] as? String, !query.isEmpty {
                var item: [String: Any] = ["query": query]
                if let domains = args["domains"] as? [String] {
                    item["domains"] = domains
                }
                return ["items": [item]]
            }
            return args
        case .webFetch:
            if args["items"] != nil { return args }
            if let url = args["url"] as? String, !url.isEmpty {
                var item: [String: Any] = ["url": url]
                if let q = args["query"] as? String, !q.isEmpty {
                    item["query"] = q
                }
                return ["items": [item]]
            }
            if let urls = args["urls"] as? [String], !urls.isEmpty {
                let items: [[String: Any]] = urls.map { ["url": $0] }
                return ["items": items]
            }
            return args
        case .deepResearch:
            return args
        }
    }

    private static func splitJSONObjects(_ text: String) -> [String] {
        var chunks: [String] = []
        var depth = 0
        var start: String.Index?
        var inString = false
        var escape = false
        var i = text.startIndex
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
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    if depth == 0 { start = i }
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0, let s = start {
                        chunks.append(String(text[s...i]))
                        start = nil
                    }
                }
            }
            i = text.index(after: i)
        }
        return chunks
    }

    private static func parseLooseToolJSON(in content: String) -> [Call] {
        var searchStart = content.startIndex
        while searchStart < content.endIndex {
            guard let start = content[searchStart...].firstIndex(where: { $0 == "[" || $0 == "{" }) else {
                return []
            }
            guard let json = extractBalancedJSON(from: content, startingAt: start) else {
                searchStart = content.index(after: start)
                continue
            }
            let parsed = parseCallsPayload(json)
            if !parsed.isEmpty {
                return parsed
            }
            searchStart = content.index(after: start)
        }
        return []
    }

    private static func stripLooseToolJSON(from content: String) -> String {
        var searchStart = content.startIndex
        while searchStart < content.endIndex {
            guard let start = content[searchStart...].firstIndex(where: { $0 == "[" || $0 == "{" }) else {
                return content
            }
            guard let json = extractBalancedJSON(from: content, startingAt: start),
                  let end = content.index(
                    start,
                    offsetBy: json.count,
                    limitedBy: content.endIndex
                  ) else {
                searchStart = content.index(after: start)
                continue
            }
            if !parseCallsPayload(json).isEmpty {
                var result = content
                result.removeSubrange(start..<end)
                return result
            }
            searchStart = content.index(after: start)
        }
        return content
    }

    private static func extractBalancedJSON(from content: String, startingAt start: String.Index) -> String? {
        let open = content[start]
        guard open == "[" || open == "{" else { return nil }
        let close: Character = open == "[" ? "]" : "}"
        var depth = 0
        var inString = false
        var escape = false
        var i = start
        while i < content.endIndex {
            let ch = content[i]
            if inString {
                if escape {
                    escape = false
                } else if ch == "\\" {
                    escape = true
                } else if ch == "\"" {
                    inString = false
                }
            } else if ch == "\"" {
                inString = true
            } else if ch == open {
                depth += 1
            } else if ch == close {
                depth -= 1
                if depth == 0 {
                    return String(content[start...i])
                }
            }
            i = content.index(after: i)
        }
        return nil
    }
}
