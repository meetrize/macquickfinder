import Foundation

/// 本机执行摘要写入模型上下文前的压缩：巨型 heredoc / 回显命令不应撑爆合成轮。
enum AILocalActionWireCompactor {
    /// 整段摘要硬上限（字符）。
    static let maxTotalChars = 8_000
    /// 单条 shell 命令可见长度。
    static let maxCommandChars = 480
    /// 单段 `--- output ---` 后输出长度。
    static let maxOutputChars = 2_000

    /// 压缩 `[MeoFind …]` 摘要，供合成/修复跟进与 `asRequestMessage` 使用。
    static func compact(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }

        var lines = trimmed.components(separatedBy: .newlines)
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("$ ") {
                let command = String(line.dropFirst(2))
                lines[i] = "$ " + truncate(command, max: maxCommandChars)
                i += 1
                continue
            }
            if line == "--- output ---" {
                let start = i + 1
                var end = start
                while end < lines.count {
                    let next = lines[end]
                    if next.hasPrefix("[MeoFind ") || next.hasPrefix("$ ") {
                        break
                    }
                    end += 1
                }
                if start < end {
                    let body = lines[start..<end].joined(separator: "\n")
                    let clipped = truncate(body, max: maxOutputChars)
                    let replacement = clipped.components(separatedBy: .newlines)
                    lines.replaceSubrange(start..<end, with: replacement)
                    i = start + replacement.count
                    continue
                }
            }
            i += 1
        }

        let joined = lines.joined(separator: "\n")
        return truncate(joined, max: maxTotalChars)
    }

    static func truncate(_ text: String, max: Int) -> String {
        guard text.count > max else { return text }
        let prefix = String(text.prefix(max))
        return prefix + "\n… (\(text.count - max) more chars)"
    }
}
