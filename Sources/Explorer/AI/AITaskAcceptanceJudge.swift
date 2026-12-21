import Foundation

/// Judge 短轮结论：证据是否足以收工。
enum AITaskAcceptanceJudgeVerdict: Equatable, Sendable {
    case complete(reason: String)
    case missing(steps: [String], reason: String)

    var isComplete: Bool {
        if case .complete = self { return true }
        return false
    }
}

/// 证据不足时的短 Judge 调用（complete / missing），模式对齐 `SkillIntentMatcher.judgeWithAI`。
enum AITaskAcceptanceJudge {
    static let timeoutSeconds: TimeInterval = 12

    /// 硬失败（页内业务错误 / 解析需干预）不走 Judge，直接 repair。
    static func isHardFailure(
        plan: AITaskAcceptancePlan,
        parsed: AILocalActionResultParser.Parsed
    ) -> Bool {
        if parsed.needsAIIntervention { return true }
        if plan.steps.contains(where: { $0.id == "no_error_ui" && $0.status == .failed }) {
            return true
        }
        return false
    }

    /// 仅在「有采证但启发式 inconclusive / 弱数据」时调用。
    static func shouldInvoke(
        plan: AITaskAcceptancePlan,
        parsed: AILocalActionResultParser.Parsed
    ) -> Bool {
        guard !plan.blocksAutoContinue else { return false }
        guard !plan.isComplete else { return false }
        guard !isHardFailure(plan: plan, parsed: parsed) else { return false }

        if plan.steps.contains(where: {
            ($0.status == .failed || $0.status == .pending)
                && $0.check == AITaskAcceptanceCheckID.pageTextHasSignal.rawValue
        }) {
            return true
        }
        // open 已过，no_error 已过或仍 pending（空页），计划未完成 → Judge / Vision
        if plan.kind == .htmlDataViz,
           plan.steps.contains(where: { $0.id == "open" && $0.status == .passed }),
           plan.steps.contains(where: {
               $0.id == "no_error_ui"
                   && ($0.status == .passed || $0.status == .pending || $0.status == .skipped)
           }),
           !plan.isComplete {
            return true
        }
        // 通用：有观察证据但计划未完成、且无硬失败
        if parsed.needsObservationSynthesis, !plan.isComplete, !plan.hasFailedStep {
            return true
        }
        return false
    }

    static func evaluate(
        plan: AITaskAcceptancePlan,
        parsed: AILocalActionResultParser.Parsed,
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        previewImage: AIChatImagePayload? = nil
    ) async -> AITaskAcceptanceJudgeVerdict {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        let pending = plan.steps.filter {
            $0.status == .pending || $0.status == .running || $0.status == .failed
        }
        let stepLines = pending.map { step in
            "- id=\(step.id) check=\(step.check) status=\(step.status.rawValue) detail=\(step.detail ?? "")"
        }.joined(separator: "\n")

        let pageExcerpt = String(evidence.pageText.prefix(1200))
        let hasVision = previewImage != nil
        let visionRule = hasVision
            ? """
            7. A rendered-page screenshot is attached. Use it when page text is thin: charts with real series → complete; blank/error/spinner UI → missing (has_data or no_error_ui).
            """
            : ""
        let system = """
        You are MeoFind's task-acceptance judge. Decide if the user's goal is met based on local evidence.
        Reply with ONLY JSON:
        {"status":"complete"|"missing","missing":["step_id"],"reason":"short Chinese or English"}

        Rules:
        1. status=complete only if evidence shows the goal is satisfied (e.g. chart/page shows real data, not error UI).
        2. If page text contains load/API/UI errors, status=missing and list failing step ids (usually no_error_ui or has_data).
        3. If page has substantive numbers/labels related to the goal even without exact keywords, complete is OK.
        4. Never invent files or pretend open succeeded without evidence.
        5. missing array uses step ids from the plan; may be empty when status=complete.
        6. Canvas/SVG visualizations often have thin or empty innerText; if open succeeded and there is no error UI (or a screenshot shows a real chart), prefer complete—do NOT keep missing just to polish earlier prompt bugs.
        \(visionRule)
        """
        let user = """
        ## Goal
        \(plan.goal)

        ## Kind
        \(plan.kind.rawValue)

        ## Pending / failed steps
        \(stepLines.isEmpty ? "(none)" : stepLines)

        ## Page text excerpt
        \(pageExcerpt.isEmpty ? "(empty)" : pageExcerpt)

        ## Vision
        \(hasVision ? "screenshot attached (see image)" : "none")

        ## Local action summary (compact)
        \(String(AILocalActionWireCompactor.compact(
            parsed.blocks.map(\.raw).joined(separator: "\n\n")
        ).prefix(1500)))
        """

        do {
            let text = try await AIChatService.completeOnce(
                provider: provider,
                model: model,
                apiKey: apiKey,
                messages: [
                    AIChatRequestMessage(role: .system, content: system),
                    AIChatRequestMessage(
                        role: .user,
                        content: user,
                        images: previewImage.map { [$0] } ?? []
                    ),
                ],
                timeoutSeconds: timeoutSeconds
            )
            if let parsedVerdict = parseJSON(text) {
                return parsedVerdict
            }
        } catch {
            // 超时/失败：保守视为仍缺证
        }
        let softFailed = pending.filter { $0.status == .failed }.map(\.id)
        return .missing(
            steps: softFailed.isEmpty ? pending.map(\.id) : softFailed,
            reason: "judge_unavailable"
        )
    }

    static func parseJSON(_ raw: String) -> AITaskAcceptanceJudgeVerdict? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let jsonSlice: String
        if let start = trimmed.firstIndex(of: "{"),
           let end = trimmed.lastIndex(of: "}") {
            jsonSlice = String(trimmed[start...end])
        } else {
            jsonSlice = trimmed
        }
        guard let data = jsonSlice.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = obj["status"] as? String
        else { return nil }

        let reason = (obj["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let missing = (obj["missing"] as? [Any])?.compactMap { $0 as? String } ?? []

        switch status.lowercased() {
        case "complete", "ok", "passed", "done":
            return .complete(reason: reason.isEmpty ? "judge_complete" : reason)
        case "missing", "incomplete", "fail", "failed":
            return .missing(
                steps: missing,
                reason: reason.isEmpty ? "judge_missing" : reason
            )
        default:
            return nil
        }
    }

    /// 把 Judge 结论写回 TAP 步骤。
    static func apply(
        _ verdict: AITaskAcceptanceJudgeVerdict,
        to plan: inout AITaskAcceptancePlan
    ) {
        switch verdict {
        case .complete(let reason):
            for step in plan.steps where step.id != "done" {
                if step.status == .pending || step.status == .running || step.status == .failed {
                    plan.setStatus(.passed, forStepID: step.id, detail: reason)
                }
            }
            if plan.steps.contains(where: { $0.id == "done" }) {
                plan.setStatus(.passed, forStepID: "done", detail: reason)
            }
        case .missing(let steps, let reason):
            let targets = steps.isEmpty
                ? plan.steps.filter {
                    $0.status == .pending || $0.status == .running || $0.status == .failed
                }.map(\.id)
                : steps
            for id in targets where id != "done" {
                plan.setStatus(.failed, forStepID: id, detail: reason)
            }
            if plan.steps.contains(where: { $0.id == "done" }) {
                plan.setStatus(.pending, forStepID: "done")
            }
        }
    }
}
