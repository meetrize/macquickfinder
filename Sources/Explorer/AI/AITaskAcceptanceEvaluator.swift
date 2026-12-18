import Foundation

/// 根据本机执行结果更新 TAP 步骤状态（优先走 check 注册表）。
enum AITaskAcceptanceEvaluator {
    static var dataSignalPatterns: [String] { AITaskAcceptanceChecks.dataSignalPatterns }

    static func inferKind(from parsed: AILocalActionResultParser.Parsed) -> AITaskAcceptanceKind? {
        let hasHTMLWrite = parsed.blocks.contains { block in
            block.kind == .write
                && (block.path?.lowercased().hasSuffix(".html") == true
                    || block.path?.lowercased().hasSuffix(".htm") == true
                    || block.raw.lowercased().contains(".html"))
        }
        let hasHTMLOpen = parsed.blocks.contains { block in
            guard block.kind == .open else { return false }
            let hay = [block.url, block.path, block.raw].compactMap { $0 }.joined().lowercased()
            return hay.contains(".html") || hay.contains(".htm")
        }
        if hasHTMLWrite || hasHTMLOpen { return .htmlDataViz }

        if parsed.blocks.contains(where: { $0.kind == .open && ($0.url?.hasPrefix("http") == true) }) {
            return .webPreview
        }
        if parsed.blocks.contains(where: { $0.kind == .shell && $0.outcome == .ok }) {
            return .localQuery
        }
        if parsed.blocks.contains(where: {
            ($0.kind == .write || $0.kind == .other) && $0.outcome == .ok
        }) {
            return .fileMutate
        }
        return nil
    }

    static func apply(
        parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        plan.round = min(plan.round + 1, plan.maxRounds)

        switch plan.kind {
        case .htmlDataViz:
            applyHTMLDataViz(parsed, to: &plan)
        case .localQuery:
            applyLocalQuery(parsed, to: &plan)
        case .webPreview:
            applyWebPreview(parsed, to: &plan)
        case .fileMutate:
            applyFileMutate(parsed, to: &plan)
        case .scriptTool:
            applyScriptTool(parsed, to: &plan)
        case .generic:
            applyGeneric(parsed, to: &plan)
        }
    }

    // MARK: - Kind handlers

    private static func applyHTMLDataViz(
        _ parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)

        applyCheck("produce", evidence: evidence, plan: &plan)

        guard evidence.lastOpen != nil else { return }

        // 能 open 到本地 HTML，视为产物已存在。
        if plan.steps.contains(where: { $0.id == "produce" && $0.status != .passed }) {
            plan.setStatus(.passed, forStepID: "produce")
        }

        applyCheck("open", evidence: evidence, plan: &plan)

        let noError = verdict(forStepID: "no_error_ui", evidence: evidence, plan: plan)
        applyVerdict(noError, toStepID: "no_error_ui", plan: &plan)
        if case .failed = noError {
            plan.setStatus(.pending, forStepID: "has_data")
            plan.setStatus(.pending, forStepID: "done")
            return
        }

        let hasData = verdict(forStepID: "has_data", evidence: evidence, plan: plan)
        applyVerdict(hasData, toStepID: "has_data", plan: &plan)
        switch hasData {
        case .passed:
            plan.setStatus(.passed, forStepID: "done")
        case .failed, .inconclusive:
            // inconclusive 先记 failed（弱信号），由 Judge 升级或确认续跑
            if case .inconclusive(let detail) = hasData {
                plan.setStatus(.failed, forStepID: "has_data", detail: detail)
            }
            plan.setStatus(.pending, forStepID: "done")
        case .skipped:
            break
        }
    }

    private static func applyLocalQuery(
        _ parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        applyCheck("probe", evidence: evidence, plan: &plan)
        if plan.steps.contains(where: { $0.id == "probe" && $0.status == .passed }) {
            plan.setStatus(.running, forStepID: "answer")
        }
    }

    private static func applyWebPreview(
        _ parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        guard evidence.lastOpen != nil else { return }
        applyCheck("open", evidence: evidence, plan: &plan)
        applyCheck("no_error_ui", evidence: evidence, plan: &plan)
    }

    private static func applyFileMutate(
        _ parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        applyCheck("mutate", evidence: evidence, plan: &plan)
        if plan.steps.contains(where: { $0.id == "mutate" && $0.status == .passed }) {
            applyCheck("verify", evidence: evidence, plan: &plan)
        }
    }

    private static func applyScriptTool(
        _ parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        applyCheck("write", evidence: evidence, plan: &plan)
        applyCheck("run", evidence: evidence, plan: &plan)
    }

    private static func applyGeneric(
        _ parsed: AILocalActionResultParser.Parsed,
        to plan: inout AITaskAcceptancePlan
    ) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        applyCheck("act", evidence: evidence, plan: &plan)
        applyCheck("evidence", evidence: evidence, plan: &plan)
    }

    // MARK: - Check helpers

    private static func applyCheck(
        _ stepID: String,
        evidence: AITaskAcceptanceEvidence,
        plan: inout AITaskAcceptancePlan
    ) {
        applyVerdict(verdict(forStepID: stepID, evidence: evidence, plan: plan), toStepID: stepID, plan: &plan)
    }

    private static func verdict(
        forStepID stepID: String,
        evidence: AITaskAcceptanceEvidence,
        plan: AITaskAcceptancePlan
    ) -> AITaskAcceptanceCheckVerdict {
        guard let step = plan.steps.first(where: { $0.id == stepID }) else {
            return .inconclusive(detail: nil)
        }
        return AITaskAcceptanceChecks.evaluate(
            checkRaw: step.check,
            evidence: evidence,
            plan: plan
        )
    }

    private static func applyVerdict(
        _ verdict: AITaskAcceptanceCheckVerdict,
        toStepID stepID: String,
        plan: inout AITaskAcceptancePlan
    ) {
        switch verdict {
        case .passed(let detail):
            plan.setStatus(.passed, forStepID: stepID, detail: detail)
        case .failed(let detail):
            plan.setStatus(.failed, forStepID: stepID, detail: detail)
        case .inconclusive(let detail):
            // 保留 pending，除非已有更强状态；弱数据路径由调用方改写。
            if plan.steps.first(where: { $0.id == stepID })?.status == .pending {
                if let detail {
                    plan.setStatus(.pending, forStepID: stepID, detail: detail)
                }
            }
        case .skipped(let detail):
            plan.setStatus(.skipped, forStepID: stepID, detail: detail)
        }
    }

    /// 标记 local_query 的「友好答案」步骤完成（synthesize 轮结束后调用）。
    static func markSynthesizeAnswered(_ plan: inout AITaskAcceptancePlan) {
        guard plan.kind == .localQuery else { return }
        if plan.steps.contains(where: { $0.id == "probe" && $0.status == .passed }) {
            plan.setStatus(.passed, forStepID: "answer")
        }
    }
}
