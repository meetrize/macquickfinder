import Foundation

/// 解析本机执行摘要（`[MeoFind write|shell|open]…`）为可展示块。
enum AILocalActionResultParser {
    enum BlockKind: String, Equatable, Sendable {
        case write
        case shell
        case open
        case other
    }

    enum BlockOutcome: Equatable, Sendable {
        case ok
        case failed
        case skipped
        case needsAttention
        case unknown
    }

    struct Block: Equatable, Identifiable, Sendable {
        var id: String { raw }
        var kind: BlockKind
        var title: String
        var outcome: BlockOutcome
        /// write / path 类目标
        var path: String?
        var byteCount: Int?
        /// shell
        var command: String?
        var exitCode: Int?
        var stillRunning: Bool
        /// 对应 `JobStore` 中的 Job，便于气泡活状态与结束。
        var jobID: UUID?
        var output: String
        /// open
        var url: String?
        var pageTitle: String?
        var openStatus: String?
        /// open 抓取的页面可见正文（`--- page ---`）
        var pageText: String?
        /// 需关注时摘取的原因行
        var attentionReason: String?
        var raw: String
    }

    struct Parsed: Equatable, Sendable {
        var blocks: [Block]
        var needsAIIntervention: Bool
        /// 成功且含观察类输出（shell stdout / open pageText），适合再打一轮友好解读。
        var needsObservationSynthesis: Bool
        /// 成功但仅为 write/mkdir 等变更、无观察输出：需再让模型继续多步任务（网站工作流等）。
        var needsWorkflowContinue: Bool
        var attentionReasons: [String]
    }

    /// 输出中命中则视为「exit 0 / loaded 仍需干预」。
    static let attentionPatterns: [String] = [
        "启动失败",
        "Address already in use",
        "EADDRINUSE",
        "Permission denied",
        "Traceback",
        "Error:",
        "error:",
        "FATAL",
        "fatal:",
        "port is already allocated",
        "bind: address already in use",
        // 网页预览语义失败（导航成功但正文异常）
        "无法读取这个目录",
        "无法读取该目录",
        "Unable to read this directory",
        "Unable to read",
        "Failed to fetch",
        // 注意：不用裸 "Not Found"/"not found"——会误伤 `which chromium` 的探测输出。
        "404 Not Found",
        "Access denied",
        "没有权限",
        "权限不足",
        "Forbidden",
        "Internal Server Error",
        "Something went wrong",
        // 行情 / 图表 HTML 假完成（open 成功但页内业务失败）
        "行情加载失败",
        "加载失败，请检查网络",
        "请检查网络后刷新",
        "数据加载失败",
        "获取行情失败",
        "接口请求失败",
        "CORS",
        "cors",
        "net::ERR_",
        "TypeError:",
        "NetworkError",
        "Load failed",
        "page_load_failed:",
        // 注意：不要把 `page_text: unavailable` 当硬失败——canvas/图表页常无 innerText，
        // 会误触发 needsAttention → 无限 repair；交给 TAP/Judge/Vision 判定。
    ]

    static func parse(
        content: String,
        messageStatus: AILocalActionStatus? = nil
    ) -> Parsed {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        // 去掉总前缀行
        let withoutPrefix: String = {
            if trimmed.hasPrefix("[MeoFind"),
               let nl = trimmed.firstIndex(of: "\n") {
                let first = String(trimmed[..<nl])
                if first.localizedCaseInsensitiveContains("动作结果")
                    || first.localizedCaseInsensitiveContains("action results") {
                    return String(trimmed[trimmed.index(after: nl)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return trimmed
        }()

        let chunks = splitBlocks(withoutPrefix)
        let blocks = chunks.map(parseBlock)
        let attentionReasons = blocks.compactMap(\.attentionReason)
        let statusNeedsHelp: Bool = {
            switch messageStatus {
            case .failed, .skipped, .mixed: return true
            case .ok, .none: return false
            }
        }()
        let needsIntervention = statusNeedsHelp
            || blocks.contains { $0.outcome == .failed || $0.outcome == .needsAttention || $0.outcome == .skipped }
        let needsSynthesis = !needsIntervention
            && blocks.contains(where: hasObservationalPayload)
        // write/mkdir 成功不会产生「可解读 stdout」，但多步技能需要自动再要一轮 actions。
        let needsWorkflow = !needsIntervention
            && !needsSynthesis
            && !blocks.isEmpty
            && (messageStatus == .ok || messageStatus == nil)
            && blocks.allSatisfy { $0.outcome == .ok || $0.outcome == .unknown }

        return Parsed(
            blocks: blocks,
            needsAIIntervention: needsIntervention,
            needsObservationSynthesis: needsSynthesis,
            needsWorkflowContinue: needsWorkflow,
            attentionReasons: attentionReasons
        )
    }

    /// shell 有实质 stdout，或 open 有页面正文 → 值得让模型提炼答案。
    static func hasObservationalPayload(_ block: Block) -> Bool {
        switch block.kind {
        case .shell:
            guard block.outcome == .ok, !block.stillRunning else { return false }
            if let range = block.raw.range(of: "--- output ---") {
                let after = block.raw[range.upperBound...]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return after.count >= 8
            }
            let trimmed = block.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 8 else { return false }
            // 排除仅含命令/exit 元数据、无真实输出的块
            if trimmed.hasPrefix("$ "), !trimmed.contains("\n") { return false }
            return true
        case .open:
            guard block.outcome == .ok else { return false }
            let page = (block.pageText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return page.count >= 8
        case .write, .other:
            return false
        }
    }

    // MARK: - Split

    private static func splitBlocks(_ text: String) -> [String] {
        let pattern = #"\[MeoFind\s+([^\]]+)\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text.isEmpty ? [] : [text]
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return text.isEmpty ? [] : [text]
        }

        var chunks: [String] = []
        for (index, match) in matches.enumerated() {
            let start = match.range.location
            let end: Int
            if index + 1 < matches.count {
                end = matches[index + 1].range.location
            } else {
                end = ns.length
            }
            let chunk = ns.substring(with: NSRange(location: start, length: end - start))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunk.isEmpty { chunks.append(chunk) }
        }
        return chunks
    }

    // MARK: - Per block

    private static func parseBlock(_ raw: String) -> Block {
        let lines = raw.components(separatedBy: .newlines)
        let header = lines.first ?? ""
        let kind = kindFromHeader(header)
        let bodyLines = Array(lines.dropFirst())
        let body = bodyLines.joined(separator: "\n")

        switch kind {
        case .write:
            return parseWrite(raw: raw, bodyLines: bodyLines, body: body)
        case .shell:
            return parseShell(raw: raw, bodyLines: bodyLines, body: body)
        case .open:
            return parseOpen(raw: raw, bodyLines: bodyLines, body: body)
        case .other:
            let status = statusLine(in: bodyLines)
            return Block(
                kind: .other,
                title: header,
                outcome: outcomeFromStatus(status),
                path: nil,
                byteCount: nil,
                command: nil,
                exitCode: nil,
                stillRunning: false,
                jobID: nil,
                output: body,
                url: nil,
                pageTitle: nil,
                openStatus: status,
                pageText: nil,
                attentionReason: nil,
                raw: raw
            )
        }
    }

    private static func kindFromHeader(_ header: String) -> BlockKind {
        let lower = header.lowercased()
        if lower.contains("write") { return .write }
        if lower.contains("shell") { return .shell }
        if lower.contains("open") { return .open }
        return .other
    }

    private static func parseWrite(raw: String, bodyLines: [String], body: String) -> Block {
        let status = statusLine(in: bodyLines)
        var path: String?
        var bytes: Int?
        // 「写入 path （N 字节）」或英文路径行
        for line in bodyLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("status:") || trimmed.hasPrefix("error:") || trimmed.hasPrefix("reason:") {
                continue
            }
            if let parsed = extractPathAndBytes(from: trimmed) {
                path = parsed.path
                bytes = parsed.bytes
                break
            }
            if trimmed.contains("/") || trimmed.hasSuffix(".py") || trimmed.hasSuffix(".html") {
                path = trimmed
                    .replacingOccurrences(of: "写入 ", with: "")
                    .replacingOccurrences(of: "已写入 ", with: "")
                break
            }
        }
        return Block(
            kind: .write,
            title: "write",
            outcome: outcomeFromStatus(status),
            path: path,
            byteCount: bytes,
            command: nil,
            exitCode: nil,
            stillRunning: false,
            jobID: nil,
            output: body,
            url: nil,
            pageTitle: nil,
            openStatus: status,
            pageText: nil,
            attentionReason: nil,
            raw: raw
        )
    }

    private static func parseShell(raw: String, bodyLines: [String], body: String) -> Block {
        var command = ""
        var exitCode: Int?
        var stillRunning = false
        var jobID: UUID?
        var outputStart: Int?

        for (index, line) in bodyLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("$ ") {
                command = String(trimmed.dropFirst(2))
            } else if trimmed.hasPrefix("jobID:") {
                let idPart = trimmed.dropFirst(6).trimmingCharacters(in: .whitespaces)
                jobID = UUID(uuidString: idPart)
            } else if trimmed.hasPrefix("exit:") {
                let codePart = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                exitCode = Int(codePart)
            } else if trimmed.hasPrefix("status:"),
                      trimmed.localizedCaseInsensitiveContains("still running") {
                stillRunning = true
            } else if trimmed == "--- output ---" {
                outputStart = index + 1
                break
            }
        }

        let output: String
        if let outputStart, outputStart < bodyLines.count {
            output = bodyLines[outputStart...].joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            output = ""
        }

        var outcome: BlockOutcome = .ok
        var attention: String?
        if let exitCode, exitCode != 0 {
            outcome = .failed
        } else if stillRunning {
            outcome = .ok
        } else if let hit = firstAttentionLine(in: output) {
            outcome = .needsAttention
            attention = hit
        }

        let status = statusLine(in: bodyLines)
        if status == "failed" { outcome = .failed }
        if status == "skipped" { outcome = .skipped }

        return Block(
            kind: .shell,
            title: "shell",
            outcome: outcome,
            path: nil,
            byteCount: nil,
            command: command.isEmpty ? nil : command,
            exitCode: exitCode,
            stillRunning: stillRunning,
            jobID: jobID,
            output: output.isEmpty ? body : output,
            url: nil,
            pageTitle: nil,
            openStatus: status,
            pageText: nil,
            attentionReason: attention,
            raw: raw
        )
    }

    private static func parseOpen(raw: String, bodyLines: [String], body: String) -> Block {
        var url: String?
        var title: String?
        var openStatus: String?
        var errorMessage: String?
        var pageStart: Int?
        for (index, line) in bodyLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("url:") {
                url = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("final:") {
                url = String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("title:") {
                title = String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("status:") {
                openStatus = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("error:") {
                errorMessage = String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if trimmed == "--- page ---" {
                pageStart = index + 1
            }
        }

        let pageText: String?
        if let pageStart, pageStart < bodyLines.count {
            let text = bodyLines[pageStart...]
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            pageText = text.isEmpty ? nil : text
        } else {
            pageText = nil
        }

        var outcome: BlockOutcome
        var attention: String?
        switch openStatus?.lowercased() {
        case "loaded", "opened_externally", "opened_in_preview", "ok":
            outcome = .ok
        case "failed", "timedout", "timed_out":
            outcome = .failed
            attention = errorMessage
        case "skipped":
            outcome = .skipped
        default:
            outcome = openStatus == nil ? .unknown : .ok
        }

        // 导航成功但页面正文含失败语义 → 需关注
        if outcome == .ok || outcome == .unknown {
            let haystack = [pageText, body].compactMap { $0 }.joined(separator: "\n")
            if let hit = firstAttentionLine(in: haystack) {
                outcome = .needsAttention
                attention = hit
            }
        }

        // 展示用状态：超时用可读文案，避免只显示 failed / timed_out
        let displayStatus: String?
        switch openStatus?.lowercased() {
        case "timed_out", "timedout":
            displayStatus = errorMessage ?? L10n.AI.Actions.openTimedOut
        case "failed":
            displayStatus = errorMessage ?? openStatus
        default:
            displayStatus = openStatus
        }

        return Block(
            kind: .open,
            title: "open",
            outcome: outcome,
            path: nil,
            byteCount: nil,
            command: nil,
            exitCode: nil,
            stillRunning: false,
            jobID: nil,
            output: pageText ?? (outcome == .failed ? (errorMessage ?? body) : body),
            url: url,
            pageTitle: title,
            openStatus: displayStatus,
            pageText: pageText,
            attentionReason: attention,
            raw: raw
        )
    }

    // MARK: - Helpers

    private static func statusLine(in lines: [String]) -> String? {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("status:") {
                return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces).lowercased()
            }
        }
        return nil
    }

    private static func outcomeFromStatus(_ status: String?) -> BlockOutcome {
        switch status {
        case "ok", "loaded", "opened_externally", "opened_in_preview": return .ok
        case "failed": return .failed
        case "skipped": return .skipped
        default: return status == nil ? .unknown : .ok
        }
    }

    private static func extractPathAndBytes(from line: String) -> (path: String, bytes: Int)? {
        // 匹配 `写入 filelist.py （9638 字节）` / `path (12 bytes)`
        let pattern = #"(\S+)\s*[（(]\s*(\d+)\s*(?:字节|bytes?)\s*[）)]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = line as NSString
        guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 3,
              let pathRange = Range(match.range(at: 1), in: line),
              let bytesRange = Range(match.range(at: 2), in: line),
              let bytes = Int(line[bytesRange])
        else { return nil }
        return (String(line[pathRange]), bytes)
    }

    static func firstAttentionLine(in output: String) -> String? {
        let lines = output.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            // `which` / 路径探测：chromium not found 等不是失败（exit 0 且常已找到 Chrome）。
            if isBenignCommandProbeNoise(trimmed) { continue }
            for pattern in attentionPatterns {
                if trimmed.localizedCaseInsensitiveContains(pattern) {
                    return trimmed
                }
            }
            // HTTP 语义 404（避免单独匹配数字 404 误伤）
            if looksLikeHTTPNotFound(trimmed) {
                return trimmed
            }
            // port … in use
            if trimmed.localizedCaseInsensitiveContains("port"),
               trimmed.localizedCaseInsensitiveContains("in use") {
                return trimmed
            }
        }
        return nil
    }

    /// `which foo` → `foo not found`；不算本机执行失败。
    static func isBenignCommandProbeNoise(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(
            of: #"^[A-Za-z0-9._+-]+ not found$"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil {
            return true
        }
        if trimmed.localizedCaseInsensitiveContains("which: no ") {
            return true
        }
        // zsh/bash：单独一行的 command not found，且无 Traceback/Error 前缀
        if trimmed.range(
            of: #"^(zsh:|bash:|sh:)?\s*[A-Za-z0-9._+/-]+:\s*command not found$"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil {
            return true
        }
        return false
    }

    static func looksLikeHTTPNotFound(_ line: String) -> Bool {
        let lower = line.lowercased()
        if lower == "not found" || lower == "404" { return true }
        if lower.contains("404") && lower.contains("not found") { return true }
        if lower.contains("http") && lower.contains("not found") { return true }
        if lower.contains("status") && lower.contains("404") { return true }
        return false
    }
}
