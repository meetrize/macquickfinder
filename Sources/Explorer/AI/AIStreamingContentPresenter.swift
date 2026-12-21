import Foundation

/// 流式回复展示分段：正文 Markdown + 友好的 meofind-actions / meofind-tools 预览（避免裸转义 JSON）。
enum AIStreamingContentPresenter {
    enum Segment: Equatable {
        case markdown(String)
        /// `body` 为围栏内 JSON 文本（可能未闭合）；`isComplete` 表示已遇到闭合 ```。
        case meofindActions(body: String, isComplete: Bool)
        case meofindTools(body: String, isComplete: Bool)
        case codeFence(language: String, body: String, isComplete: Bool)
    }

    struct ActionDraft: Equatable, Identifiable {
        var id: String { "\(op)-\(path ?? "")-\(contentCharCount)" }
        var op: AIFileActionSuggestion.Op
        var path: String?
        var contentCharCount: Int
        /// 已解码的正文预览（真实换行，非 `\n` 字面量）。
        var contentPreview: String
        var isParsedComplete: Bool
    }

    struct ToolDraft: Equatable, Identifiable {
        var id: String { "\(tool.rawValue)-\(detail)-\(isParsedComplete)" }
        var tool: AIToolName
        /// 给人看的一行摘要（查询词 / 主机名等）。
        var detail: String
        var isParsedComplete: Bool
    }

    static func segments(from content: String) -> [Segment] {
        // DSML / 尖括号标签先归一；裸 tool JSON 再收成 tools 段，避免聊天气泡刷 `{"query":…}`。
        let content = AIActionDSMLNormalizer.normalize(content)
        var result: [Segment] = []
        var cursor = content.startIndex

        while cursor < content.endIndex {
            guard let fenceStart = content.range(of: "```", range: cursor..<content.endIndex) else {
                let rest = String(content[cursor...])
                appendUnfencedSegments(rest, into: &result)
                break
            }

            if fenceStart.lowerBound > cursor {
                let prose = String(content[cursor..<fenceStart.lowerBound])
                if !prose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    result.append(.markdown(prose))
                }
            }

            let afterTicks = fenceStart.upperBound
            let lineEnd = content[afterTicks...].firstIndex(of: "\n") ?? content.endIndex
            let language = String(content[afterTicks..<lineEnd])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let bodyStart = lineEnd < content.endIndex ? content.index(after: lineEnd) : content.endIndex

            if let close = content.range(of: "```", range: bodyStart..<content.endIndex) {
                let body = String(content[bodyStart..<close.lowerBound])
                result.append(classifyFence(language: language, body: body, isComplete: true))
                cursor = close.upperBound
                if cursor < content.endIndex, content[cursor] == "\n" {
                    cursor = content.index(after: cursor)
                }
            } else {
                let body = String(content[bodyStart...])
                result.append(classifyFence(language: language, body: body, isComplete: false))
                break
            }
        }

        return result
    }

    private static func classifyFence(language: String, body: String, isComplete: Bool) -> Segment {
        if language.hasPrefix("meofind-actions") {
            return .meofindActions(body: body, isComplete: isComplete)
        }
        if language.hasPrefix("meofind-tools") {
            return .meofindTools(body: body, isComplete: isComplete)
        }
        // 模型常误用 ```json / 无语言标记输出工具调用。
        if language.isEmpty || language == "json" || language.hasPrefix("json") {
            if looksLikeWebToolsPayload(body) {
                return .meofindTools(body: body, isComplete: isComplete)
            }
        }
        return .codeFence(language: language, body: body, isComplete: isComplete)
    }

    private static func looksLikeWebToolsPayload(_ body: String) -> Bool {
        if !MeoFindToolsParser.parseCallsPayload(body).isEmpty {
            return true
        }
        let lower = body.lowercased()
        return lower.contains("\"tool\"")
            && (lower.contains("web_search")
                || lower.contains("web_fetch")
                || lower.contains("deep_research"))
    }

    /// 无围栏正文：把裸 tools / actions JSON 收成卡片段，其余当 Markdown。
    private static func appendUnfencedSegments(_ text: String, into result: inout [Segment]) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if !MeoFindToolsParser.parseCallsPayload(trimmed).isEmpty {
            result.append(.meofindTools(body: trimmed, isComplete: true))
            return
        }
        if !AIActionParser.decodeActions(trimmed).isEmpty {
            result.append(.meofindActions(body: trimmed, isComplete: true))
            return
        }

        // 正文里夹杂独立 JSON 对象时，尽量拆出 tools，避免 query 泄漏成可见源码。
        if let start = trimmed.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = AIActionParser.endIndexOfJSONValue(in: trimmed, from: start) {
            let json = String(trimmed[start..<end])
            let preface = String(trimmed[trimmed.startIndex..<start])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(trimmed[end...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !MeoFindToolsParser.parseCallsPayload(json).isEmpty {
                if !preface.isEmpty { result.append(.markdown(preface)) }
                result.append(.meofindTools(body: json, isComplete: true))
                if !suffix.isEmpty { appendUnfencedSegments(suffix, into: &result) }
                return
            }
            if !AIActionParser.decodeActions(json).isEmpty {
                if !preface.isEmpty { result.append(.markdown(preface)) }
                result.append(.meofindActions(body: json, isComplete: true))
                if !suffix.isEmpty { appendUnfencedSegments(suffix, into: &result) }
                return
            }
        }

        result.append(.markdown(text))
    }

    /// 从 meofind-tools / 工具形 JSON 提取友好草稿。
    static func toolDrafts(from fenceBody: String) -> [ToolDraft] {
        let complete = MeoFindToolsParser.parseCallsPayload(fenceBody)
        if !complete.isEmpty {
            return complete.map { call in
                ToolDraft(
                    tool: call.tool,
                    detail: humanDetail(for: call.tool, arguments: call.arguments),
                    isParsedComplete: true
                )
            }
        }
        return extractPartialToolDrafts(from: fenceBody)
    }

    private static func extractPartialToolDrafts(from body: String) -> [ToolDraft] {
        var drafts: [ToolDraft] = []
        var search = body.startIndex
        while search < body.endIndex {
            guard let toolKey = body.range(of: "\"tool\"", range: search..<body.endIndex)
                    ?? body.range(of: "\"name\"", range: search..<body.endIndex) else {
                break
            }
            let sliceStart = toolKey.lowerBound
            let nextTool = body.range(of: "\"tool\"", range: toolKey.upperBound..<body.endIndex)?.lowerBound
                ?? body.range(of: "\"name\"", range: toolKey.upperBound..<body.endIndex)?.lowerBound
                ?? body.endIndex
            let slice = String(body[sliceStart..<nextTool])
            if let draft = partialToolDraft(fromObjectSlice: slice) {
                drafts.append(draft)
            }
            search = nextTool
        }
        return drafts
    }

    private static func partialToolDraft(fromObjectSlice slice: String) -> ToolDraft? {
        let nameRaw = stringValue(forKey: "tool", in: slice)
            ?? stringValue(forKey: "name", in: slice)
            ?? ""
        guard let tool = AIToolName(rawValue: nameRaw) else { return nil }
        let query = stringValue(forKey: "query", in: slice, allowIncomplete: true)
        let url = stringValue(forKey: "url", in: slice, allowIncomplete: true)
        var args: [String: Any] = [:]
        if let query, !query.isEmpty { args["query"] = query }
        if let url, !url.isEmpty { args["url"] = url }
        let normalized = MeoFindToolsParser.normalizeArguments(tool: tool, args: args)
        return ToolDraft(
            tool: tool,
            detail: humanDetail(for: tool, arguments: normalized),
            isParsedComplete: false
        )
    }

    private static func humanDetail(for tool: AIToolName, arguments: [String: Any]) -> String {
        switch tool {
        case .webSearch:
            if let items = arguments["items"] as? [[String: Any]],
               let query = items.first?["query"] as? String,
               !query.isEmpty {
                return query
            }
            if let query = arguments["query"] as? String, !query.isEmpty {
                return query
            }
            return ""
        case .webFetch:
            if let items = arguments["items"] as? [[String: Any]],
               let urlString = items.first?["url"] as? String,
               !urlString.isEmpty {
                return friendlyURL(urlString)
            }
            if let urlString = arguments["url"] as? String, !urlString.isEmpty {
                return friendlyURL(urlString)
            }
            return ""
        case .deepResearch:
            if let q = arguments["query"] as? String, !q.isEmpty { return q }
            if let q = arguments["question"] as? String, !q.isEmpty { return q }
            if let q = arguments["prompt"] as? String, !q.isEmpty { return q }
            return ""
        }
    }

    private static func friendlyURL(_ string: String) -> String {
        guard let url = URL(string: string) else { return string }
        if let host = url.host, !host.isEmpty {
            let path = url.path
            if path.isEmpty || path == "/" {
                return host
            }
            let clipped = path.count > 36 ? String(path.prefix(36)) + "…" : path
            return host + clipped
        }
        return string
    }

    /// 从可能不完整的 meofind-actions JSON 中提取可展示草稿。
    static func actionDrafts(from fenceBody: String) -> [ActionDraft] {
        let complete = AIActionParser.decodeActions(fenceBody)
        if !complete.isEmpty {
            return complete.map { item in
                let body = item.content ?? ""
                return ActionDraft(
                    op: item.op,
                    path: item.path ?? item.to ?? item.from,
                    contentCharCount: body.count,
                    contentPreview: String(body.prefix(240)),
                    isParsedComplete: true
                )
            }
        }
        return extractPartialDrafts(from: fenceBody)
    }

    // MARK: - Partial JSON heuristics

    private static func extractPartialDrafts(from body: String) -> [ActionDraft] {
        var drafts: [ActionDraft] = []
        // 按粗粒度拆对象：找 `"op"` 出现位置。
        var search = body.startIndex
        while search < body.endIndex {
            guard let opKey = body.range(of: "\"op\"", range: search..<body.endIndex) else { break }
            let sliceStart = opKey.lowerBound
            let nextOp = body.range(
                of: "\"op\"",
                range: opKey.upperBound..<body.endIndex
            )?.lowerBound ?? body.endIndex
            let slice = String(body[sliceStart..<nextOp])
            if let draft = partialDraft(fromObjectSlice: slice) {
                drafts.append(draft)
            }
            search = nextOp
        }
        return drafts
    }

    private static func partialDraft(fromObjectSlice slice: String) -> ActionDraft? {
        let opRaw = stringValue(forKey: "op", in: slice)
            ?? stringValue(forKey: "operation", in: slice)
            ?? ""
        let op = AIFileActionSuggestion.Op(raw: opRaw)
        guard op != .unknown else { return nil }

        let path = stringValue(forKey: "path", in: slice)
            ?? stringValue(forKey: "url", in: slice)
            ?? stringValue(forKey: "to", in: slice)
            ?? stringValue(forKey: "from", in: slice)
            ?? stringValue(forKey: "command", in: slice)

        let contentRaw = stringValue(forKey: "content", in: slice, allowIncomplete: true)
            ?? stringValue(forKey: "command", in: slice, allowIncomplete: true)
            ?? stringValue(forKey: "cmd", in: slice, allowIncomplete: true)
            ?? ""

        return ActionDraft(
            op: op,
            path: path,
            contentCharCount: contentRaw.count,
            contentPreview: String(contentRaw.prefix(240)),
            isParsedComplete: false
        )
    }

    /// 读取 JSON 字符串字段；`allowIncomplete` 时允许未闭合引号（流式截断）。
    private static func stringValue(
        forKey key: String,
        in text: String,
        allowIncomplete: Bool = false
    ) -> String? {
        guard let keyRange = text.range(of: "\"\(key)\"") else { return nil }
        var i = keyRange.upperBound
        while i < text.endIndex, text[i].isWhitespace || text[i] == ":" {
            i = text.index(after: i)
        }
        guard i < text.endIndex, text[i] == "\"" else { return nil }
        i = text.index(after: i)

        var result = ""
        var escape = false
        while i < text.endIndex {
            let ch = text[i]
            if escape {
                switch ch {
                case "n": result.append("\n")
                case "r": result.append("\r")
                case "t": result.append("\t")
                case "\"", "\\", "/": result.append(ch)
                case "u":
                    let hexStart = text.index(after: i)
                    if let hexEnd = text.index(hexStart, offsetBy: 4, limitedBy: text.endIndex) {
                        let hex = String(text[hexStart..<hexEnd])
                        if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                            result.append(Character(scalar))
                        }
                        i = hexEnd
                        escape = false
                        continue
                    }
                    result.append(ch)
                default:
                    result.append(ch)
                }
                escape = false
                i = text.index(after: i)
            } else if ch == "\\" {
                escape = true
                i = text.index(after: i)
            } else if ch == "\"" {
                return result
            } else {
                result.append(ch)
                i = text.index(after: i)
            }
        }
        return allowIncomplete ? result : nil
    }
}
