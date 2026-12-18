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
enum AIShellDetachRisk {
    static func detects(_ command: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if lower.contains("nohup") { return true }
        if lower.contains("disown") { return true }
        if lower.contains("setsid") { return true }
        // 行尾或管道后的后台 `&`（排除 `&&` / `>&` / `2>&1`）。
        if hasStandaloneBackgroundAmpersand(trimmed) { return true }
        return false
    }

    private static func hasStandaloneBackgroundAmpersand(_ command: String) -> Bool {
        let scalars = Array(command.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "&" {
                let prev = i > 0 ? scalars[i - 1] : nil
                let next = i + 1 < scalars.count ? scalars[i + 1] : nil
                let prevIsAmp = prev == "&"
                let nextIsAmp = next == "&"
                let prevIsRedirect = prev == ">"
                if !prevIsAmp && !nextIsAmp && !prevIsRedirect {
                    // 允许 `2>&1`：数字后接 `>&`
                    if let prev, CharacterSet.decimalDigits.contains(prev), next == ">" {
                        i += 1
                        continue
                    }
                    return true
                }
            }
            i += 1
        }
        return false
    }
}
