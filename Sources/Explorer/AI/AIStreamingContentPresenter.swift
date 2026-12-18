import Foundation

/// 流式回复展示分段：正文 Markdown + 友好的 meofind-actions 预览（避免裸转义 JSON）。
enum AIStreamingContentPresenter {
    enum Segment: Equatable {
        case markdown(String)
        /// `body` 为围栏内 JSON 文本（可能未闭合）；`isComplete` 表示已遇到闭合 ```。
        case meofindActions(body: String, isComplete: Bool)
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

    static func segments(from content: String) -> [Segment] {
        // DSML 泄漏先归一成 meofind-actions 围栏，避免聊天里刷原始标签。
        let content = AIActionDSMLNormalizer.normalize(content)
        var result: [Segment] = []
        var cursor = content.startIndex

        while cursor < content.endIndex {
            guard let fenceStart = content.range(of: "```", range: cursor..<content.endIndex) else {
                let rest = String(content[cursor...])
                if !rest.isEmpty { result.append(.markdown(rest)) }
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
                if language.hasPrefix("meofind-actions") {
                    result.append(.meofindActions(body: body, isComplete: true))
                } else {
                    result.append(.codeFence(language: language, body: body, isComplete: true))
                }
                cursor = close.upperBound
                if cursor < content.endIndex, content[cursor] == "\n" {
                    cursor = content.index(after: cursor)
                }
            } else {
                let body = String(content[bodyStart...])
                if language.hasPrefix("meofind-actions") {
                    result.append(.meofindActions(body: body, isComplete: false))
                } else {
                    result.append(.codeFence(language: language, body: body, isComplete: false))
                }
                break
            }
        }

        return result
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
