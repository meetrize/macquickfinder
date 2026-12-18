import Foundation

/// AI 触发的 Shell Job 溯源信息（窗口 / 会话 / 提示词）。
struct AIJobProvenance: Equatable, Sendable {
    /// 创建该 Job 的 Explorer 窗口布局 ID。
    var ownerLayoutID: UUID
    var sessionID: UUID?
    var userMessageID: UUID?
    var assistantMessageID: UUID?
    var actionIndex: Int?
    /// 列表短标题（提示词首行或命令摘要）。
    var purposeTitle: String
    /// 用户提示摘录，供管理器展示。
    var userPromptExcerpt: String?
    /// 命令疑似 nohup / `&` / disown 等脱管语法。
    var detachRisk: Bool

    static func makePurposeTitle(
        promptExcerpt: String?,
        command: String,
        maxLength: Int = 40
    ) -> String {
        if let promptExcerpt {
            let line = promptExcerpt
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            if let line, !line.isEmpty {
                return truncate(String(line), maxLength: maxLength)
            }
        }
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "AI shell" }
        return truncate(trimmed, maxLength: maxLength)
    }

    static func makePromptExcerpt(_ text: String?, maxLength: Int = 80) -> String? {
        guard let text else { return nil }
        let compact = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compact.isEmpty else { return nil }
        return truncate(compact, maxLength: maxLength)
    }

    private static func truncate(_ text: String, maxLength: Int) -> String {
        guard text.count > maxLength else { return text }
        return String(text.prefix(maxLength - 1)) + "…"
    }
}

/// 检测 shell 命令是否可能脱离 MeoFind 进程组管理。
///
/// 故意忽略 URL 查询串、引号/heredoc 正文里的 `&`，避免天气 API 等误报。
enum AIShellDetachRisk {
    static func detects(_ command: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        // 先去掉引号与 heredoc 正文，再在「外壳」上找脱管语法。
        let shellSurface = stripQuotedAndHeredocBodies(trimmed)
        let lower = shellSurface.lowercased()
        if containsToken(lower, "nohup") { return true }
        if containsToken(lower, "disown") { return true }
        if containsToken(lower, "setsid") { return true }
        if hasBackgroundAmpersandToken(shellSurface) { return true }
        return false
    }

    /// 去掉 `'…'` / `"…"` / `<<['"]?WORD … WORD` 正文，保留外壳结构。
    static func stripQuotedAndHeredocBodies(_ command: String) -> String {
        var result = ""
        var i = command.startIndex
        let end = command.endIndex

        while i < end {
            let ch = command[i]
            if ch == "'" || ch == "\"" {
                let quote = ch
                result.append(" ")
                i = command.index(after: i)
                while i < end {
                    let c = command[i]
                    if c == "\\" {
                        let next = command.index(after: i)
                        if next < end { i = command.index(after: next) } else { i = next }
                        continue
                    }
                    if c == quote {
                        i = command.index(after: i)
                        break
                    }
                    i = command.index(after: i)
                }
                continue
            }

            // Heredoc: <<[-]?['"]?WORD['"]?
            if ch == "<",
               command.index(after: i) < end,
               command[command.index(after: i)] == "<" {
                var j = command.index(i, offsetBy: 2)
                if j < end, command[j] == "-" { j = command.index(after: j) }
                var quote: Character?
                if j < end, command[j] == "'" || command[j] == "\"" {
                    quote = command[j]
                    j = command.index(after: j)
                }
                var word = ""
                while j < end {
                    let c = command[j]
                    if let quote {
                        if c == quote {
                            j = command.index(after: j)
                            break
                        }
                        word.append(c)
                        j = command.index(after: j)
                        continue
                    }
                    if c.isWhitespace || c == ";" || c == "|" || c == "&" || c == ")" {
                        break
                    }
                    word.append(c)
                    j = command.index(after: j)
                }
                if !word.isEmpty {
                    result.append(" ")
                    // 跳到结束标记行（单独一行的 WORD）
                    i = j
                    let marker = word
                    while i < end {
                        // 找换行后的行首
                        if command[i] == "\n" {
                            let lineStart = command.index(after: i)
                            var lineEnd = lineStart
                            while lineEnd < end, command[lineEnd] != "\n" {
                                lineEnd = command.index(after: lineEnd)
                            }
                            let line = command[lineStart..<lineEnd]
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if line == marker {
                                i = lineEnd
                                break
                            }
                            i = lineEnd
                            continue
                        }
                        i = command.index(after: i)
                    }
                    continue
                }
            }

            result.append(ch)
            i = command.index(after: i)
        }
        return result
    }

    private static func containsToken(_ haystack: String, _ token: String) -> Bool {
        guard let range = haystack.range(of: token) else { return false }
        let beforeOK: Bool = {
            if range.lowerBound == haystack.startIndex { return true }
            let prev = haystack[haystack.index(before: range.lowerBound)]
            return !(prev.isLetter || prev.isNumber || prev == "_")
        }()
        let afterOK: Bool = {
            if range.upperBound == haystack.endIndex { return true }
            let next = haystack[range.upperBound]
            return !(next.isLetter || next.isNumber || next == "_")
        }()
        return beforeOK && afterOK
    }

    /// 仅识别 shell 后台 `&` 记号（如 `cmd &`），忽略 URL `a=1&b=2`、`&&`、`>&`、`2>&1`。
    private static func hasBackgroundAmpersandToken(_ command: String) -> Bool {
        let scalars = Array(command.unicodeScalars)
        var i = 0
        while i < scalars.count {
            if scalars[i] == "&" {
                let prev = i > 0 ? scalars[i - 1] : nil
                let next = i + 1 < scalars.count ? scalars[i + 1] : nil
                if prev == "&" || next == "&" {
                    i += 1
                    continue
                }
                if prev == ">" {
                    i += 1
                    continue
                }
                // `2>&1`
                if let prev, CharacterSet.decimalDigits.contains(prev), next == ">" {
                    i += 1
                    continue
                }
                // 后台 `&`：前为空白/分隔符或行首；后为空白/分隔符或行尾。
                // 排除 `param=1&other=`（前后都是标识符/数字）。
                let prevIsBoundary = prev == nil || CharacterSet.whitespacesAndNewlines.contains(prev!)
                    || prev == ";" || prev == "|" || prev == "(" || prev == ")"
                let nextIsBoundary = next == nil || CharacterSet.whitespacesAndNewlines.contains(next!)
                    || next == ";" || next == "|" || next == ")" || next == "#"
                if prevIsBoundary && nextIsBoundary {
                    return true
                }
            }
            i += 1
        }
        return false
    }
}
