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
}

/// check 注册表：确定性评估； inconclusive 交给 Judge。
enum AITaskAcceptanceChecks {
    /// 粗粒度信号：页文像有业务数据（图表/行情等）。
    static let dataSignalPatterns: [String] = [
        "收盘", "开盘", "成交", "K线", "kline", "candlestick",
        "close", "open", "volume", "high", "low",
        "GB", "MB", "剩余", "Avail", "Filesystem",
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
            if open.outcome == .needsAttention || open.outcome == .failed {
                return .failed(detail: open.attentionReason ?? open.pageText)
            }
            let page = evidence.pageText
            if page.isEmpty || page.contains("page_text: unavailable") {
                return .failed(detail: "page_text: unavailable")
            }
            if evidence.parsed.needsAIIntervention {
                return .failed(detail: evidence.parsed.attentionReasons.first)
            }
            return .passed(detail: nil)

        case .pageTextHasSignal:
            let page = evidence.pageText
            if page.isEmpty || page.contains("page_text: unavailable") {
                return .failed(detail: "page_text: unavailable")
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
        }
    }

    static func pageLooksLikeData(_ page: String) -> Bool {
        let lower = page.lowercased()
        if dataSignalPatterns.contains(where: { lower.contains($0.lowercased()) }) {
            return true
        }
        let digitLines = page.split(separator: "\n").filter { line in
            line.filter(\.isNumber).count >= 2
        }
        return digitLines.count >= 3
    }

    /// 已注册 check 列表（设置页 / 文档用）。
    static var registeredCheckIDs: [String] {
        AITaskAcceptanceCheckID.allCases.map(\.rawValue)
    }
}
