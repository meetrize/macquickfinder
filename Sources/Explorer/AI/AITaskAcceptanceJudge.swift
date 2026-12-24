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

/// Judge 规则档：数据可视化偏严；静态 HTML 交付不要求图表信号。
enum AITaskAcceptanceJudgeProfile: String, Sendable, Equatable {
    case dataViz
    case staticHTML
    case generic

    /// 由 TAP kind + goal/rubric 推断（GWP-15）。
    static func resolve(plan: AITaskAcceptancePlan) -> AITaskAcceptanceJudgeProfile {
        let blob = [plan.goal, plan.acceptanceRubric ?? ""]
            .joined(separator: " ")
            .lowercased()
        if looksLikeDataViz(blob) { return .dataViz }
        if looksLikeStaticHTML(blob) { return .staticHTML }
        switch plan.kind {
        case .htmlDataViz:
            // web_local_html 也映射到 htmlDataViz；无图表词时按静态站处理，避免假 missing。
            return looksLikeDataViz(blob) ? .dataViz : .staticHTML
        case .webPreview, .fileMutate, .scriptTool, .localQuery:
            return .generic
        case .generic:
            return looksLikeStaticHTML(blob) ? .staticHTML : .generic
        }
    }

    private static func looksLikeDataViz(_ text: String) -> Bool {
        let keys = [
            "图表", "可视化", "行情", "k线", "kline", "chart", "dashboard",
            "竞速", "bar race", "candlestick", "数据可视化", "echarts",
        ]
        return keys.contains { text.contains($0) }
    }

    private static func looksLikeStaticHTML(_ text: String) -> Bool {
        let keys = [
            "三页", "多页", "静态", "互链", "互相链接", "about.html", "gallery.html",
            "index.html", "styles.css", "无外链", "cdn", "static site", "multipage",
        ]
        return keys.contains { text.contains($0) }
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
        // 流程投影：accept / verify 步 pending|failed 且有观察证据
        if plan.steps.contains(where: {
            ($0.id == "accept" || $0.check == "judge" || $0.check.contains("judge"))
                && ($0.status == .pending || $0.status == .failed || $0.status == .running)
        }), parsed.needsObservationSynthesis || !parsed.blocks.isEmpty {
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

    /// 可单测的 Judge 提示构造（不发起网络）。
    static func makePromptPayload(
        plan: AITaskAcceptancePlan,
        parsed: AILocalActionResultParser.Parsed,
        previewImage: AIChatImagePayload? = nil
    ) -> (system: String, user: String, profile: AITaskAcceptanceJudgeProfile) {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        let profile = AITaskAcceptanceJudgeProfile.resolve(plan: plan)
        let pending = plan.steps.filter {
            $0.status == .pending || $0.status == .running || $0.status == .failed
        }
        let stepLines = pending.map { step in
            "- id=\(step.id) check=\(step.check) status=\(step.status.rawValue) detail=\(step.detail ?? "")"
        }.joined(separator: "\n")

        let pageExcerpt = String(evidence.pageText.prefix(1200))
        let hasVision = previewImage != nil
        let rubric = (plan.acceptanceRubric ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let profileRules: String = {
            switch profile {
            case .dataViz:
                return """
                Profile=data_viz:
                1. status=complete only if evidence shows the goal is satisfied (e.g. chart/page shows real data, not error UI).
                2. If page text contains load/API/UI errors, status=missing and list failing step ids (usually no_error_ui or has_data).
                3. If page has substantive numbers/labels related to the goal even without exact keywords, complete is OK.
                4. Canvas/SVG visualizations often have thin or empty innerText; if open succeeded and there is no error UI (or a screenshot shows a real chart), prefer complete—do NOT keep missing just to polish earlier prompt bugs.
                """
            case .staticHTML:
                return """
                Profile=static_html:
                1. Do NOT require chart/series/has_data signals. Static multipage sites are complete when deliverable files exist, preview opened without error UI, and (if the goal asks) cross-page links appear in evidence (href / multi html writes / shell).
                2. If goal mentions multiple pages (e.g. index/about/gallery) and evidence shows multiple .html writes or hrefs between them, prefer complete.
                3. If open succeeded and page has no business/load error text, prefer complete unless rubric explicitly unmet.
                4. Only status=missing when evidence clearly lacks required files/links/error-free preview relative to goal+rubric.
                """
            case .generic:
                return """
                Profile=generic:
                1. status=complete only if evidence shows the user's goal and rubric are satisfied.
                2. If page/shell text contains clear errors, status=missing with failing step ids.
                3. Prefer complete when required checks already soft-pass and no error UI.
                """
            }
        }()

        let visionRule = hasVision
            ? (
                profile == .dataViz
                    ? """
                    Vision: A rendered-page screenshot is attached. Use it when page text is thin: charts with real series → complete; blank/error/spinner UI → missing (has_data or no_error_ui).
                    """
                    : """
                    Vision: A rendered-page screenshot is attached. Blank/error/spinner → missing; readable static page / nav → complete is OK.
                    """
            )
            : ""

        let system = """
        You are MeoFind's task-acceptance judge. Decide if the user's goal is met based on local evidence.
        Reply with ONLY JSON:
        {"status":"complete"|"missing","missing":["step_id"],"reason":"short Chinese or English"}

        \(profileRules)
        Shared:
        - Never invent files or pretend open succeeded without evidence.
        - missing array uses step ids from the plan; may be empty when status=complete.
        - Honor the Acceptance rubric when present; it overrides profile defaults when more specific.
        \(visionRule)
        """

        let user = """
        ## Goal
        \(plan.goal)

        ## Kind
        \(plan.kind.rawValue)

        ## Judge profile
        \(profile.rawValue)

        ## Acceptance rubric
        \(rubric.isEmpty ? "(none)" : rubric)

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
        return (system, user, profile)
    }

    static func evaluate(
        plan: AITaskAcceptancePlan,
        parsed: AILocalActionResultParser.Parsed,
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        previewImage: AIChatImagePayload? = nil
    ) async -> AITaskAcceptanceJudgeVerdict {
        let pending = plan.steps.filter {
            $0.status == .pending || $0.status == .running || $0.status == .failed
        }
        let payload = makePromptPayload(plan: plan, parsed: parsed, previewImage: previewImage)

        do {
            let text = try await AIChatService.completeOnce(
                provider: provider,
                model: model,
                apiKey: apiKey,
                messages: [
                    AIChatRequestMessage(role: .system, content: payload.system),
                    AIChatRequestMessage(
                        role: .user,
                        content: payload.user,
                        images: previewImage.map { [$0] } ?? []
                    ),
                ],
                timeoutSeconds: timeoutSeconds
            )
            if let parsedVerdict = parseJSON(text) {
                return parsedVerdict
            }
        } catch {
            // 超时/网络失败：见下方 soft fallback
        }
        // Judge 不可用时：静态 HTML / 有本机证据则软通过，避免 8 轮 judge_unavailable 死循环。
        if softCompleteWhenJudgeUnavailable(plan: plan, parsed: parsed, profile: payload.profile) {
            return .complete(reason: "judge_unavailable_soft_pass")
        }
        let softFailed = pending.filter { $0.status == .failed }.map(\.id)
        return .missing(
            steps: softFailed.isEmpty ? pending.map(\.id) : softFailed,
            reason: "judge_unavailable"
        )
    }

    /// Judge 超时/解析失败时的本地软收口（GWP Phase2 修假失败）。
    static func softCompleteWhenJudgeUnavailable(
        plan: AITaskAcceptancePlan,
        parsed: AILocalActionResultParser.Parsed,
        profile: AITaskAcceptanceJudgeProfile
    ) -> Bool {
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        if parsed.needsAIIntervention { return false }
        let openOK = evidence.lastOpen.map { $0.outcome == .ok || $0.outcome == .needsAttention } ?? false
        let shellOK = evidence.parsed.blocks.contains {
            $0.kind == .shell && ($0.outcome == .ok || $0.exitCode == 0)
        }
        let hrefOK = !AITaskAcceptanceChecks.htmlHrefTargets(in: evidence.hrefHaystack).isEmpty
            || AITaskAcceptanceChecks.shellLinkVerifyLooksOK(evidence)
        let multiHTML = evidence.writtenHTMLBasenames.count >= 2
            || Set(AITaskAcceptanceChecks.htmlBasenames(in: evidence.hrefHaystack))
            .filter { $0.hasSuffix(".html") || $0.hasSuffix(".htm") }.count >= 2

        switch profile {
        case .staticHTML:
            // 打开成功，或 shell 互链脚本成功，或已有多页/链接证据 → 不因 Judge 宕机硬失败。
            return openOK || (shellOK && (hrefOK || multiHTML)) || (hrefOK && multiHTML)
        case .generic:
            return openOK && (shellOK || hrefOK || evidence.hasWriteOK)
        case .dataViz:
            // 图表族仍偏严：仅 open 成功且无错误 UI 时才软过（避免假绿）。
            return openOK
                && !AITaskAcceptanceJudge.isHardFailure(plan: plan, parsed: parsed)
                && AITaskAcceptanceChecks.htmlVizLooksVisuallyAcceptable(
                    evidence: evidence,
                    openPassed: true,
                    noErrorPassed: true
                )
        }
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
