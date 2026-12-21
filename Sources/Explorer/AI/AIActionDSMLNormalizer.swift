import Foundation

/// 将 DeepSeek 等模型泄漏到 `content` 的 DSML / 伪工具调用，归一成 ` ```meofind-actions` 围栏。
/// 网关偶发不把 tool_calls 结构化；标记有全角 `｜`、ASCII `|`、双竖线 `||`、夹空格等变体。
/// 同时兼容模型误用的 XML 标签：`<meofind-actions>…</meofind-actions>` / `<meofind-tools>…`。
enum AIActionDSMLNormalizer {
    /// 归一成标准 markdown 围栏；无特殊标记时原样返回。
    static func normalize(_ raw: String) -> String {
        // 先把尖括号标签改成 ``` 围栏，避免聊天里显示源码、且解析器认不到。
        var text = rewriteAngleBracketMeoFindTags(raw)
        guard looksLikeDSML(text) else { return text }

        // 先把常见变体压成规范 ASCII 标记，再结构化改写。
        text = canonicalizeMarkers(text)
        for marker in ["｜DSML｜", "|DSML|"] {
            text = rewriteDSML(in: text, marker: marker)
        }

        // 结构化失败时：从全文捞可解码的 actions JSON，并剥掉残留 DSML 标签。
        if looksLikeDSML(text) || text.contains("|DSML|") || text.contains("｜DSML｜") {
            text = salvageActionsJSON(from: text)
        }
        return text
    }

    // MARK: - XML-style <meofind-actions> / <meofind-tools>

    /// `<meofind-actions>[{…}]</meofind-actions>` → ```meofind-actions … ```
    /// 流式未闭合时也改成围栏开头，便于分段 UI 出卡片而非裸标签。
    static func rewriteAngleBracketMeoFindTags(_ raw: String) -> String {
        var text = raw
        for name in ["meofind-actions", "meofind-tools"] {
            text = rewriteOneAngleBracketTag(in: text, name: name)
        }
        return text
    }

    private static func rewriteOneAngleBracketTag(in text: String, name: String) -> String {
        let openNeedle = "<\(name)"
        let closeNeedle = "</\(name)>"
        var result = ""
        var cursor = text.startIndex

        while cursor < text.endIndex {
            guard let open = text.range(
                of: openNeedle,
                options: [.caseInsensitive],
                range: cursor..<text.endIndex
            ) else {
                result += text[cursor...]
                break
            }

            // 确认是标签：`<meofind-actions` 后接空白或 `>`，避免误伤普通英文。
            let afterName = open.upperBound
            guard afterName < text.endIndex else {
                result += text[cursor...]
                break
            }
            let boundary = text[afterName]
            guard boundary == ">" || boundary.isWhitespace || boundary == "/" else {
                result += text[cursor..<afterName]
                cursor = afterName
                continue
            }

            result += text[cursor..<open.lowerBound]

            guard let gt = text.range(of: ">", range: afterName..<text.endIndex) else {
                // 开口标签未写完：保留原文，等下一帧流式补全。
                result += text[open.lowerBound...]
                break
            }
            let bodyStart = gt.upperBound

            if let close = text.range(
                of: closeNeedle,
                options: [.caseInsensitive],
                range: bodyStart..<text.endIndex
            ) {
                let body = String(text[bodyStart..<close.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                result += "\n```\(name)\n\(body)\n```\n"
                cursor = close.upperBound
            } else {
                // 流式：只有开标签 → 转成未闭合围栏，交给分段渲染出「生成中」卡片。
                let body = String(text[bodyStart...])
                result += "\n```\(name)\n\(body)"
                break
            }
        }

        return result
    }

    static func looksLikeDSML(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("dsml") { return true }
        if lower.contains("tool_calls") && lower.contains("invoke") { return true }
        if lower.contains("invoke name=") && (lower.contains("meofind-actions") || lower.contains(#""op""#)) {
            return true
        }
        // `< | DSML |` / `<||DSML||` 等夹空格/双竖线
        if text.range(
            of: #"<[\s|｜]*DSML[\s|｜]*"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil {
            return true
        }
        return false
    }

    // MARK: - Canonicalize

    /// 把 `<||DSML||`、`< | DSML |`、全角竖线等压成 `<|DSML|` / `</|DSML|`。
    static func canonicalizeMarkers(_ raw: String) -> String {
        var s = raw
        // 全角竖线统一，便于后续再映到 ASCII（保留一份全角路径给 rewrite）。
        // 双竖线 / 夹空白：`<||DSML||xxx>` → `<|DSML|xxx>`
        let patterns: [(String, String)] = [
            (#"<\|\|DSML\|\|"#, "<|DSML|"),
            (#"</\|\|DSML\|\|"#, "</|DSML|"),
            (#"<\|\s*DSML\s*\|"#, "<|DSML|"),
            (#"</\|\s*DSML\s*\|"#, "</|DSML|"),
            (#"<｜\s*DSML\s*｜"#, "<｜DSML｜"),
            (#"</｜\s*DSML\s*｜"#, "</｜DSML｜"),
        ]
        for (pattern, replacement) in patterns {
            if let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(s.startIndex..<s.endIndex, in: s)
                s = re.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: replacement)
            }
        }
        return s
    }

    // MARK: - Structured rewrite

    private static func rewriteDSML(in text: String, marker: String) -> String {
        let callsOpen = "<\(marker)tool_calls>"
        let callsOpenAlt = "<\(marker)calls>"
        let callsClose = "</\(marker)tool_calls>"
        let callsCloseAlt = "</\(marker)calls>"
        let invokeOpen = "<\(marker)invoke"
        let invokeClose = "</\(marker)invoke>"
        let paramClose = "</\(marker)parameter>"

        var result = ""
        var cursor = text.startIndex

        while cursor < text.endIndex {
            let searchRange = cursor..<text.endIndex
            let openRange =
                text.range(of: callsOpen, options: [.caseInsensitive], range: searchRange)
                ?? text.range(of: callsOpenAlt, options: [.caseInsensitive], range: searchRange)
                ?? text.range(of: invokeOpen, options: [.caseInsensitive], range: searchRange)

            guard let open = openRange else {
                result += text[cursor...]
                break
            }

            result += text[cursor..<open.lowerBound]

            let blockStart = open.lowerBound
            var blockEnd = text.endIndex
            if let close = text.range(of: callsClose, options: [.caseInsensitive], range: open.upperBound..<text.endIndex) {
                blockEnd = close.upperBound
            } else if let close = text.range(of: callsCloseAlt, options: [.caseInsensitive], range: open.upperBound..<text.endIndex) {
                blockEnd = close.upperBound
            } else if let invClose = text.range(of: invokeClose, options: [.caseInsensitive], range: open.upperBound..<text.endIndex) {
                blockEnd = invClose.upperBound
            }

            let block = String(text[blockStart..<blockEnd])
            let fences = extractFences(from: block, marker: marker, paramClose: paramClose)
            if fences.isEmpty {
                if let json = firstDecodableActionsJSON(in: block) {
                    result += "\n```meofind-actions\n\(json)\n```\n"
                }
            } else {
                for fence in fences {
                    result += "\n```meofind-actions\n\(fence)\n```\n"
                }
            }
            cursor = blockEnd
        }

        return result
    }

    private static func extractFences(from block: String, marker: String, paramClose: String) -> [String] {
        var fences: [String] = []
        let invokePattern = #"<\#(NSRegularExpression.escapedPattern(for: marker))invoke\s+name="([^"]+)""#
        guard let invokeRe = try? NSRegularExpression(pattern: invokePattern, options: [.caseInsensitive]) else {
            return fences
        }
        let ns = block as NSString
        let matches = invokeRe.matches(in: block, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            guard match.numberOfRanges >= 2,
                  let nameRange = Range(match.range(at: 1), in: block) else { continue }
            let name = String(block[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = ns.substring(from: match.range.upperBound)
            if let paramJSON = firstParameterValue(in: rest, marker: marker, paramClose: paramClose) {
                let trimmed = paramJSON.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, firstDecodableActionsJSON(in: trimmed) != nil || trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
                    fences.append(trimmed)
                    continue
                }
            }
            if name.localizedCaseInsensitiveContains("meofind") || name.localizedCaseInsensitiveContains("action"),
               let json = firstDecodableActionsJSON(in: rest) {
                fences.append(json)
            }
        }
        if fences.isEmpty, let json = firstDecodableActionsJSON(in: block) {
            fences.append(json)
        }
        return fences
    }

    private static func firstParameterValue(in text: String, marker: String, paramClose: String) -> String? {
        let openNeedle = "<\(marker)parameter"
        guard let open = text.range(of: openNeedle, options: [.caseInsensitive]) else { return nil }
        guard let gt = text.range(of: ">", range: open.upperBound..<text.endIndex) else { return nil }
        let valueStart = gt.upperBound
        if let close = text.range(of: paramClose, options: [.caseInsensitive], range: valueStart..<text.endIndex) {
            return String(text[valueStart..<close.lowerBound])
        }
        return String(text[valueStart...])
    }

    // MARK: - Salvage

    /// 剥 DSML 标签 + 提取可解析的 actions JSON，拼成围栏。
    private static func salvageActionsJSON(from text: String) -> String {
        var jsonBodies: [String] = []
        var search = text.startIndex
        while search < text.endIndex {
            guard let start = text[search...].firstIndex(where: { $0 == "[" || $0 == "{" }) else { break }
            guard let end = AIActionParser.endIndexOfJSONValue(in: text, from: start) else {
                break
            }
            let slice = String(text[start..<end])
            if firstDecodableActionsJSON(in: slice) != nil {
                jsonBodies.append(slice)
                search = end
                continue
            }
            search = text.index(after: start)
        }

        let stripped = stripDSMLTags(text)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if jsonBodies.isEmpty {
            return stripped.isEmpty ? text : stripped
        }

        var out = ""
        // 保留非 DSML 前言（若有）
        if let firstJSON = text.range(of: jsonBodies[0]),
           firstJSON.lowerBound > text.startIndex {
            let preface = stripDSMLTags(String(text[text.startIndex..<firstJSON.lowerBound]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !preface.isEmpty, !looksLikeDSML(preface) {
                out += preface + "\n\n"
            }
        }
        for body in jsonBodies {
            out += "```meofind-actions\n\(body)\n```\n\n"
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripDSMLTags(_ text: String) -> String {
        var s = text
        let patterns = [
            #"</?[\s|｜]*DSML[\s|｜]*[^>]*>"#,
            #"</?\|+DSML\|+[^>]*>"#,
            #"</?｜+DSML｜+[^>]*>"#,
        ]
        for pattern in patterns {
            if let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(s.startIndex..<s.endIndex, in: s)
                s = re.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "")
            }
        }
        return s
    }

    /// 返回能解出至少一条已知 op 的 JSON 切片；否则 nil。
    private static func firstDecodableActionsJSON(in text: String) -> String? {
        var search = text.startIndex
        while search < text.endIndex {
            guard let start = text[search...].firstIndex(where: { $0 == "[" || $0 == "{" }) else {
                return nil
            }
            guard let end = AIActionParser.endIndexOfJSONValue(in: text, from: start) else {
                return nil
            }
            let slice = String(text[start..<end])
            let decoded = AIActionParser.decodeActions(slice)
            if !decoded.isEmpty {
                return slice
            }
            search = text.index(after: start)
        }
        return nil
    }
}
