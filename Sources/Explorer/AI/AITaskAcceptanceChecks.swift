import Foundation

/// 步骤上的 `check` 字符串对应的确定性检查（模板库注册表）。
enum AITaskAcceptanceCheckID: String, CaseIterable, Sendable {
    case fileExists = "file_exists"
    case openStatusOK = "open_status_ok"
    case pageTextNotMatch = "page_text_not_match"
    case pageTextHasSignal = "page_text_has_signal"
    case allPriorPassed = "all_prior_passed"
    case shellStdoutOK = "shell_stdout_ok"
    case synthesizeOK = "synthesize_ok"
    case mutateOK = "mutate_ok"
    case optionalVerify = "optional_verify"
    case shellExit0 = "shell_exit_0"
    case actionsOK = "actions_ok"
    case hasEvidence = "has_evidence"
    /// 至少 2 个不同的成功写入的 .html（静态多页交付）。
    case htmlMultiWritten = "html_multi_written"
    /// 页文 / shell / write 原文中出现指向其它 html 的 href 信号（互链）。
    case htmlHrefSignal = "html_href_signal"

    static func resolve(_ raw: String) -> AITaskAcceptanceCheckID? {
        AITaskAcceptanceCheckID(rawValue: raw)
    }
}

enum AITaskAcceptanceCheckVerdict: Equatable, Sendable {
    case passed(detail: String?)
    case failed(detail: String?)
    /// 证据不足、需 Judge 短轮判定。
    case inconclusive(detail: String?)
    case skipped(detail: String?)
}

/// 从本机结果抽出的采证上下文。
struct AITaskAcceptanceEvidence: Sendable {
    let parsed: AILocalActionResultParser.Parsed

    var lastOpen: AILocalActionResultParser.Block? {
        parsed.blocks.last(where: { $0.kind == .open })
    }

    var pageText: String {
        (lastOpen?.pageText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasHTMLWriteOK: Bool {
        parsed.blocks.contains {
            $0.kind == .write
                && ($0.outcome == .ok || $0.outcome == .unknown)
                && (
                    $0.path?.lowercased().hasSuffix(".html") == true
                        || $0.path?.lowercased().hasSuffix(".htm") == true
                        || $0.raw.lowercased().contains(".html")
                )
        }
    }

    var hasWriteOK: Bool {
        parsed.blocks.contains {
            ($0.kind == .write || $0.kind == .other) && $0.outcome == .ok
        }
    }

    var hasShellObservationalOK: Bool {
        parsed.blocks.contains {
            $0.kind == .shell
                && $0.outcome == .ok
                && AILocalActionResultParser.hasObservationalPayload($0)
        }
    }

    /// 成功 write 的 .html 基名（小写、去重）。
    var writtenHTMLBasenames: Set<String> {
        var names: Set<String> = []
        for block in parsed.blocks where block.kind == .write
            && (block.outcome == .ok || block.outcome == .unknown) {
            let candidates = [block.path, block.raw].compactMap { $0 }
            for text in candidates {
                for name in AITaskAcceptanceChecks.htmlBasenames(in: text) {
                    names.insert(name)
                }
            }
        }
        return names
    }

    /// 用于互链探测的文本池。
    var hrefHaystack: String {
        var parts: [String] = [pageText]
        for block in parsed.blocks {
            parts.append(block.raw)
            if !block.output.isEmpty { parts.append(block.output) }
            if let page = block.pageText { parts.append(page) }
        }
        return parts.joined(separator: "\n")
    }
}

/// check 注册表：确定性评估； inconclusive 交给 Judge。
enum AITaskAcceptanceChecks {
    /// 粗粒度信号：页文像有业务数据（图表/行情/人口竞速等）。
    static let dataSignalPatterns: [String] = [
        "收盘", "开盘", "成交", "K线", "kline", "candlestick",
        "close", "open", "volume", "high", "low",
        "GB", "MB", "剩余", "Avail", "Filesystem",
        // 人口 / 省级可视化（避免裸 chart/canvas 等过宽词误伤）
        "人口", "常住", "万人", "省份", "省级", "自治区", "直辖市",
        "排行", "排名", "竞速", "bar race", "barrace", "population",
        "广东", "山东", "河南", "江苏", "四川", "河北", "湖南", "安徽",
    ]

    static func evaluate(
        checkRaw: String,
        evidence: AITaskAcceptanceEvidence,
        plan: AITaskAcceptancePlan
    ) -> AITaskAcceptanceCheckVerdict {
        guard let id = AITaskAcceptanceCheckID.resolve(checkRaw) else {
            return .inconclusive(detail: "unknown_check:\(checkRaw)")
        }
        return evaluate(id, evidence: evidence, plan: plan)
    }

    static func evaluate(
        _ id: AITaskAcceptanceCheckID,
        evidence: AITaskAcceptanceEvidence,
        plan: AITaskAcceptancePlan
    ) -> AITaskAcceptanceCheckVerdict {
        switch id {
        case .fileExists:
            if evidence.hasHTMLWriteOK || evidence.hasWriteOK || evidence.lastOpen != nil {
                return .passed(detail: nil)
            }
            return .inconclusive(detail: nil)

        case .openStatusOK:
            guard let open = evidence.lastOpen else { return .inconclusive(detail: nil) }
            switch open.outcome {
            case .ok, .needsAttention:
                return .passed(detail: open.openStatus)
            case .failed:
                return .failed(detail: open.attentionReason ?? open.openStatus)
            case .skipped, .unknown:
                return .inconclusive(detail: open.openStatus)
            }

        case .pageTextNotMatch:
            guard let open = evidence.lastOpen else { return .inconclusive(detail: nil) }
            if open.outcome == .failed {
                return .failed(detail: open.attentionReason ?? open.openStatus)
            }
            // 明确业务/加载错误才硬失败；空页或抓取失败交给 Judge/Vision，避免 canvas 页死循环。
            if open.outcome == .needsAttention {
                let reason = (open.attentionReason ?? "").lowercased()
                if reason.contains("page_text: unavailable") || reason.isEmpty {
                    return .inconclusive(detail: open.attentionReason ?? "page_text: unavailable")
                }
                return .failed(detail: open.attentionReason ?? open.pageText)
            }
            let page = evidence.pageText
            if page.isEmpty || page.contains("page_text: unavailable") {
                return .inconclusive(detail: "page_text: unavailable")
            }
            if evidence.parsed.needsAIIntervention,
               let reason = evidence.parsed.attentionReasons.first,
               !reason.lowercased().contains("page_text: unavailable") {
                return .failed(detail: reason)
            }
            return .passed(detail: nil)

        case .pageTextHasSignal:
            let page = evidence.pageText
            if page.isEmpty || page.contains("page_text: unavailable") {
                // 空页不等于失败：可视化可能全在 canvas 上，交 Judge / 软通过。
                return .inconclusive(detail: "page_text: unavailable")
            }
            if pageLooksLikeData(page) {
                return .passed(detail: String(page.prefix(80)))
            }
            // 有正文但启发式未命中 → 交给 Judge，勿武断失败。
            return .inconclusive(detail: L10n.AI.Acceptance.detailWeakDataSignal)

        case .allPriorPassed:
            let prior = plan.steps.filter { $0.id != "done" }
            if prior.allSatisfy({ $0.status == .passed || $0.status == .skipped })
                && prior.contains(where: { $0.status == .passed }) {
                return .passed(detail: nil)
            }
            if prior.contains(where: { $0.status == .failed }) {
                return .failed(detail: nil)
            }
            return .inconclusive(detail: nil)

        case .shellStdoutOK:
            if evidence.hasShellObservationalOK { return .passed(detail: nil) }
            if evidence.parsed.needsAIIntervention {
                return .failed(detail: evidence.parsed.attentionReasons.first)
            }
            return .inconclusive(detail: nil)

        case .synthesizeOK:
            return .inconclusive(detail: nil)

        case .mutateOK:
            if evidence.hasWriteOK { return .passed(detail: nil) }
            if evidence.parsed.needsAIIntervention {
                return .failed(detail: evidence.parsed.attentionReasons.first)
            }
            return .inconclusive(detail: nil)

        case .optionalVerify:
            return .skipped(detail: L10n.AI.Acceptance.detailVerifyOptional)

        case .shellExit0:
            guard let shell = evidence.parsed.blocks.last(where: { $0.kind == .shell }) else {
                return .inconclusive(detail: nil)
            }
            if shell.outcome == .ok, shell.exitCode == 0 || shell.exitCode == nil {
                return .passed(detail: nil)
            }
            return .failed(detail: shell.attentionReason)

        case .actionsOK:
            if evidence.parsed.blocks.isEmpty { return .inconclusive(detail: nil) }
            return .passed(detail: nil)

        case .hasEvidence:
            if evidence.parsed.needsObservationSynthesis
                || evidence.parsed.blocks.contains(where: {
                    AILocalActionResultParser.hasObservationalPayload($0)
                }) {
                return .passed(detail: nil)
            }
            if evidence.parsed.needsAIIntervention {
                return .failed(detail: evidence.parsed.attentionReasons.first)
            }
            return .inconclusive(detail: nil)

        case .htmlMultiWritten:
            // 成功 write 优先；亦接受页文/href/shell 中出现的多个 html 基名（验收轮未必重写文件）。
            let written = evidence.writtenHTMLBasenames
            let referenced = htmlHrefTargets(in: evidence.hrefHaystack)
                .union(Set(htmlBasenames(in: evidence.hrefHaystack)))
            let names = written.union(referenced).filter {
                $0.hasSuffix(".html") || $0.hasSuffix(".htm")
            }
            if names.count >= 2 {
                return .passed(detail: names.sorted().joined(separator: ","))
            }
            if shellLinkVerifyLooksOK(evidence) {
                return .passed(detail: "shell_link_verify")
            }
            if let only = names.first, names.count == 1 {
                return .inconclusive(detail: "single_html:\(only)")
            }
            return .inconclusive(detail: "no_html_writes")

        case .htmlHrefSignal:
            let hrefs = htmlHrefTargets(in: evidence.hrefHaystack)
            if hrefs.count >= 2 {
                return .passed(detail: hrefs.sorted().joined(separator: ","))
            }
            // 单页预览里已能看到指向另一页的链接，仍算弱通过信号。
            if hrefs.count == 1, evidence.lastOpen != nil {
                return .passed(detail: hrefs.first)
            }
            // Python/shell 互链脚本常打印 all_ok / 页名列表，不一定带 href= 字面量。
            if shellLinkVerifyLooksOK(evidence) {
                return .passed(detail: "shell_link_verify")
            }
            if evidence.hrefHaystack.lowercased().contains("href") {
                return .inconclusive(detail: "href_present_but_unresolved")
            }
            return .inconclusive(detail: "no_href_signal")
        }
    }

    /// shell 互链/多页验收脚本的成功启发式（不要求 stdout 含 `href=`）。
    static func shellLinkVerifyLooksOK(_ evidence: AITaskAcceptanceEvidence) -> Bool {
        let shells = evidence.parsed.blocks.filter {
            $0.kind == .shell && ($0.outcome == .ok || $0.exitCode == 0)
        }
        guard !shells.isEmpty else { return false }
        let text = evidence.hrefHaystack.lowercased()
        let markers = [
            "all_ok", "all ok", "links ok", "href ok", "cross-link", "crosslink",
            "互链", "验证通过", "all_ok=true", "all_ok = true", "ok=true",
            "passed", "success",
        ]
        if markers.contains(where: { text.contains($0) }) {
            return true
        }
        let knownPages = ["index.html", "about.html", "gallery.html", "contact.html", "home.html"]
        let hit = knownPages.filter { text.contains($0) }
        if hit.count >= 2 { return true }
        // 任意 ≥2 个不同 html 基名出现在 shell 输出
        let fromShell = Set(htmlBasenames(in: shells.map(\.raw).joined(separator: "\n")
            + "\n" + shells.map(\.output).joined(separator: "\n")))
            .filter { $0.hasSuffix(".html") || $0.hasSuffix(".htm") }
        return fromShell.count >= 2
    }

    /// 从路径或正文提取 `*.html` / `*.htm` 基名。
    static func htmlBasenames(in text: String) -> [String] {
        let pattern = #"([A-Za-z0-9_\-./]+\.(?:html?|HTML?))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match -> String? in
            guard let r = Range(match.range(at: 1), in: text) else { return nil }
            return (text[r] as NSString).lastPathComponent.lowercased()
        }
    }

    /// 提取 `href` 指向的 html 基名（去重）。
    static func htmlHrefTargets(in text: String) -> Set<String> {
        let patterns = [
            #"href\s*=\s*["']([^"']+\.(?:html?|HTML?))["']"#,
            #"href\s*=\s*([^\s>]+\.(?:html?|HTML?))"#,
        ]
        var names: Set<String> = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in regex.matches(in: text, range: range) {
                guard match.numberOfRanges > 1,
                      let r = Range(match.range(at: 1), in: text)
                else { continue }
                let base = (String(text[r]) as NSString).lastPathComponent.lowercased()
                if base.hasSuffix(".html") || base.hasSuffix(".htm") {
                    names.insert(base)
                }
            }
        }
        return names
    }

    static func pageLooksLikeData(_ page: String) -> Bool {
        let lower = page.lowercased()
        if dataSignalPatterns.contains(where: { lower.contains($0.lowercased()) }) {
            return true
        }
        let digitLines = page.split(separator: "\n").filter { line in
            line.filter(\.isNumber).count >= 2
        }
        if digitLines.count >= 3 { return true }
        // 单行/密集正文里有较多数字（竞速条、年份轴等）
        let digitCount = page.filter(\.isNumber).count
        if digitCount >= 12, page.count >= 40 { return true }
        return false
    }

    /// HTML 可视化：open 干净且页文有一定实质内容时，弱信号可软通过，避免无限 repair。
    static func htmlVizLooksVisuallyAcceptable(
        evidence: AITaskAcceptanceEvidence,
        openPassed: Bool,
        noErrorPassed: Bool
    ) -> Bool {
        guard openPassed else { return false }
        let page = evidence.pageText
        if page.isEmpty || page.contains("page_text: unavailable") {
            // 无正文时仅当 open 成功且未标业务错误：仍不足以软通过 has_data，留给 Judge。
            return false
        }
        if pageLooksLikeData(page) { return true }
        // open + 无错误 UI 已过，且页文有可读内容并含数字（避免纯 placeholder 误通过）
        let digits = page.filter(\.isNumber).count
        if noErrorPassed, page.count >= 40, digits >= 4 {
            return true
        }
        return false
    }

    /// 已注册 check 列表（设置页 / 文档用）。
    static var registeredCheckIDs: [String] {
        AITaskAcceptanceCheckID.allCases.map(\.rawValue)
    }
}
