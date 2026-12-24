import Foundation

/// 将本机动作结果映射到引导式流程当前节点（复用 Check 注册表，不另造判定）。
enum AIWorkflowNodeEvaluator {
    /// 更新 Run 节点状态；返回是否发生状态变化。
    @discardableResult
    static func apply(
        parsed: AILocalActionResultParser.Parsed,
        to run: inout AIGuidedWorkflowRun
    ) -> Bool {
        guard let definition = run.definition else { return false }
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        var changed = false

        // 确定焦点节点：running → verifying → 与本次动作 hint 匹配的 ready → 第一个 ready
        let focusID = focusNodeID(run: run, definition: definition, parsed: parsed)
        guard let focusID,
              let node = definition.node(id: focusID),
              var status = run.nodeStatuses[focusID]
        else { return false }

        if status == .ready || status == .pending {
            status = .running
            run.nodeStatuses[focusID] = status
            run.currentNodeID = focusID
            run.phase = .running
            changed = true
        }

        let hardFail = parsed.needsAIIntervention

        if hardFail {
            run.nodeStatuses[focusID] = .failed
            run.phase = .repairLoop
            run.updatedAt = Date()
            blockDownstream(of: focusID, in: &run)
            return true
        }

        let writtenPaths = AIGuidedWorkflowDeliverableIO.paths(from: parsed)
        if !writtenPaths.isEmpty {
            run.mergeDeliverablePaths(nodeId: focusID, paths: writtenPaths)
        }

        switch node.verify.type {
        case .none:
            // 分析/计划类：有本机成功动作或仅对话推进时，先标 passed（后续可由 Judge 收紧）。
            if parsed.blocks.contains(where: { $0.outcome == .ok }) || parsed.blocks.isEmpty {
                run.nodeStatuses[focusID] = .passed
                run.notePassed(nodeID: focusID)
                changed = true
            }
        case .human:
            run.nodeStatuses[focusID] = .verifying
            run.phase = .verifying
            changed = true
        case .judge, .judgeVisionOptional:
            // 分析/方案类且尚无本机动作：软通过，避免卡在等 Judge。
            if parsed.blocks.isEmpty,
               node.kind == .analyze || node.kind == .design || node.kind == .plan {
                run.nodeStatuses[focusID] = .passed
                run.notePassed(nodeID: focusID)
                changed = true
            } else {
                run.nodeStatuses[focusID] = .verifying
                run.phase = .verifying
                changed = true
            }
        case .check:
            run.nodeStatuses[focusID] = .verifying
            let (aggregate, checkTraces) = evaluateChecksDetailed(
                node.verify.checkIds,
                evidence: evidence,
                actionsHint: node.actionsHint,
                parsed: parsed
            )
            run.upsertTrace(nodeId: focusID) { trace in
                trace.lastCheckResults = checkTraces
                trace.lastEvidenceExcerpt = AIWorkflowNodeTrace.truncate(
                    evidenceExcerpt(from: evidence),
                    limit: AIWorkflowNodeTrace.maxExcerptChars
                )
            }
            switch aggregate {
            case .passed:
                run.nodeStatuses[focusID] = .passed
                run.notePassed(nodeID: focusID)
                run.phase = .running
                changed = true
            case .failed:
                run.nodeStatuses[focusID] = .failed
                run.phase = .repairLoop
                blockDownstream(of: focusID, in: &run)
                changed = true
            case .inconclusive:
                // 静态多页：shell 互链脚本已成功时勿等 Judge（避免 judge_unavailable 死循环）。
                if AITaskAcceptanceChecks.shellLinkVerifyLooksOK(evidence)
                    || (node.kind == .verifyRuntime
                        && evidence.lastOpen.map { $0.outcome == .ok || $0.outcome == .needsAttention } == true
                        && !parsed.needsAIIntervention) {
                    run.nodeStatuses[focusID] = .passed
                    run.notePassed(nodeID: focusID)
                    run.phase = .running
                    run.upsertTrace(nodeId: focusID) { trace in
                        trace.lastJudgeStatus = "soft_pass"
                        trace.lastJudgeReason = AITaskAcceptanceChecks.shellLinkVerifyLooksOK(evidence)
                            ? "shell_link_verify"
                            : "open_ok_skip_weak_page_text"
                    }
                    changed = true
                } else {
                    // 保持 verifying，交 Judge
                    changed = true
                }
            }
        }

        if (run.nodeStatuses[focusID] ?? .pending).satisfiesDependency {
            run.unlockReadyNodes()
            if run.allRequiredSatisfied {
                run.phase = .completed
            } else if let next = run.firstReadyNodeID {
                run.currentNodeID = next
            }
        }

        run.updatedAt = Date()
        return changed
    }

    /// 纯对话节点（分析/方案/计划等）可在无本机动作时推进。
    static func canAdvanceWithoutLocalAction(_ node: AIWorkflowNode) -> Bool {
        switch node.kind {
        case .analyze, .design, .plan:
            return true
        case .humanGate:
            return false
        case .implement, .test, .verifyRuntime, .ocrOrVision, .deploy, .deliver, .accept:
            // 仅当既无动作提示又无 check 时，才允许纯文本收口（极少见）。
            return node.verify.type == .none && node.actionsHint.isEmpty && node.verify.checkIds.isEmpty
        }
    }

    /// 助手纯文本回合结束后：将可软通过的当前节点标为 passed 并解锁下游。
    @discardableResult
    static func advanceAfterTextOnlyReply(
        on run: inout AIGuidedWorkflowRun
    ) -> Bool {
        guard let definition = run.definition else { return false }
        let focusID = run.currentNodeID
            ?? definition.nodes.first(where: {
                let st = run.nodeStatuses[$0.id] ?? .pending
                return st == .running || st == .ready || st == .verifying
            })?.id
        guard let focusID, let node = definition.node(id: focusID) else { return false }
        guard canAdvanceWithoutLocalAction(node) else { return false }
        let st = run.nodeStatuses[focusID] ?? .pending
        guard st == .ready || st == .running || st == .verifying else { return false }

        run.nodeStatuses[focusID] = .passed
        run.notePassed(nodeID: focusID)
        run.phase = .running
        run.unlockReadyNodes()
        if run.allRequiredSatisfied {
            run.phase = .completed
            run.currentNodeID = nil
        } else {
            run.currentNodeID = run.firstReadyNodeID
        }
        run.updatedAt = Date()
        return true
    }

    /// 人工门禁确认。
    static func confirmHumanGate(nodeID: String, on run: inout AIGuidedWorkflowRun) {
        guard let node = run.definition?.node(id: nodeID),
              node.kind == .humanGate || node.verify.type == .human
        else { return }
        run.nodeStatuses[nodeID] = .passed
        run.notePassed(nodeID: nodeID)
        run.phase = .running
        run.unlockReadyNodes()
        run.updatedAt = Date()
        if run.allRequiredSatisfied {
            run.phase = .completed
        }
    }

    /// Judge complete → 当前 verifying 节点通过。
    static func applyJudgeComplete(
        on run: inout AIGuidedWorkflowRun,
        reason: String? = nil,
        rawJSON: String? = nil
    ) {
        let id = run.currentNodeID
            ?? run.nodeStatuses.first(where: { $0.value == .verifying })?.key
        guard let id else { return }
        run.nodeStatuses[id] = .passed
        run.notePassed(nodeID: id)
        run.recordJudge(nodeId: id, status: "complete", reason: reason, rawJSON: rawJSON)
        run.phase = .running
        run.unlockReadyNodes()
        if run.allRequiredSatisfied {
            run.phase = .completed
        }
        run.updatedAt = Date()
    }

    /// Judge missing → 当前节点失败。
    static func applyJudgeMissing(
        on run: inout AIGuidedWorkflowRun,
        reason: String? = nil,
        rawJSON: String? = nil
    ) {
        let id = run.currentNodeID
            ?? run.nodeStatuses.first(where: { $0.value == .verifying })?.key
        guard let id else { return }
        run.nodeStatuses[id] = .failed
        run.recordJudge(nodeId: id, status: "missing", reason: reason, rawJSON: rawJSON)
        run.phase = .repairLoop
        blockDownstream(of: id, in: &run)
        run.updatedAt = Date()
    }

    // MARK: - Internals

    private enum CheckAggregate {
        case passed
        case failed
        case inconclusive
    }

    private static func focusNodeID(
        run: AIGuidedWorkflowRun,
        definition: AIWorkflowDefinition,
        parsed: AILocalActionResultParser.Parsed
    ) -> String? {
        if let current = run.currentNodeID,
           let st = run.nodeStatuses[current],
           st == .running || st == .verifying || st == .ready || st == .failed {
            return current
        }
        if let running = definition.nodes.first(where: {
            run.nodeStatuses[$0.id] == .running || run.nodeStatuses[$0.id] == .verifying
        }) {
            return running.id
        }

        let actionKinds = Set(parsed.blocks.map(\.kind))
        let ready = definition.nodes.filter { run.nodeStatuses[$0.id] == .ready }
        if let matched = ready.first(where: { node in
            guard !node.actionsHint.isEmpty else { return false }
            return node.actionsHint.contains { hint in
                switch hint.lowercased() {
                case "write": return actionKinds.contains(.write)
                case "open": return actionKinds.contains(.open)
                case "shell": return actionKinds.contains(.shell)
                default: return false
                }
            }
        }) {
            return matched.id
        }
        return ready.first?.id ?? definition.nodes.first?.id
    }

    private static func evaluateChecks(
        _ checkIds: [String],
        evidence: AITaskAcceptanceEvidence,
        actionsHint: [String],
        parsed: AILocalActionResultParser.Parsed
    ) -> CheckAggregate {
        evaluateChecksDetailed(checkIds, evidence: evidence, actionsHint: actionsHint, parsed: parsed).0
    }

    /// 供侧栏「刷新证据」复用（不改节点状态）。
    static func refreshCheckTraces(
        checkIds: [String],
        evidence: AITaskAcceptanceEvidence,
        actionsHint: [String],
        parsed: AILocalActionResultParser.Parsed
    ) -> (checkTraces: [AIWorkflowCheckTrace], evidenceExcerpt: String) {
        let traces = evaluateChecksDetailed(
            checkIds,
            evidence: evidence,
            actionsHint: actionsHint,
            parsed: parsed
        ).1
        return (traces, evidenceExcerpt(from: evidence))
    }

    private static func evaluateChecksDetailed(
        _ checkIds: [String],
        evidence: AITaskAcceptanceEvidence,
        actionsHint: [String],
        parsed: AILocalActionResultParser.Parsed
    ) -> (CheckAggregate, [AIWorkflowCheckTrace]) {
        if checkIds.isEmpty {
            // 无 checkIds：按 actionsHint 粗判
            if actionsHint.contains("write"),
               parsed.blocks.contains(where: { $0.kind == .write && $0.outcome == .ok }) {
                return (.passed, [.init(checkId: "actionsHint:write", verdict: "passed", detail: nil)])
            }
            if actionsHint.contains("open"),
               parsed.blocks.contains(where: { $0.kind == .open && ($0.outcome == .ok || $0.outcome == .needsAttention) }) {
                return (.passed, [.init(checkId: "actionsHint:open", verdict: "passed", detail: nil)])
            }
            if actionsHint.contains("shell"),
               parsed.blocks.contains(where: { $0.kind == .shell && $0.outcome == .ok }) {
                return (.passed, [.init(checkId: "actionsHint:shell", verdict: "passed", detail: nil)])
            }
            return (.inconclusive, [.init(checkId: "actionsHint", verdict: "inconclusive", detail: nil)])
        }

        var anyFailed = false
        var anyInconclusive = false
        var anyPassed = false
        var traces: [AIWorkflowCheckTrace] = []
        let temp = AITaskAcceptancePlan(
            goal: "",
            kind: .generic,
            steps: checkIds.map { AITaskAcceptanceStep(id: $0, title: $0, check: $0) },
            round: 1,
            maxRounds: 8
        )
        for rawID in checkIds {
            let verdict = AITaskAcceptanceChecks.evaluate(
                checkRaw: rawID,
                evidence: evidence,
                plan: temp
            )
            switch verdict {
            case .passed(let detail):
                anyPassed = true
                traces.append(.init(checkId: rawID, verdict: "passed", detail: detail))
            case .skipped(let detail):
                anyPassed = true
                traces.append(.init(checkId: rawID, verdict: "skipped", detail: detail))
            case .failed(let detail):
                anyFailed = true
                traces.append(.init(checkId: rawID, verdict: "failed", detail: detail))
            case .inconclusive(let detail):
                anyInconclusive = true
                traces.append(.init(checkId: rawID, verdict: "inconclusive", detail: detail))
            }
        }
        if anyFailed { return (.failed, traces) }
        if anyInconclusive { return (.inconclusive, traces) }
        if anyPassed { return (.passed, traces) }
        return (.inconclusive, traces)
    }

    private static func evidenceExcerpt(from evidence: AITaskAcceptanceEvidence) -> String {
        let page = evidence.pageText
        if !page.isEmpty { return page }
        return evidence.parsed.blocks.map(\.raw).joined(separator: "\n---\n")
    }

    private static func blockDownstream(of failedID: String, in run: inout AIGuidedWorkflowRun) {
        guard let definition = run.definition else { return }
        for node in definition.nodes {
            guard node.dependsOn.contains(failedID) else { continue }
            let st = run.nodeStatuses[node.id] ?? .pending
            if st == .pending || st == .ready {
                run.nodeStatuses[node.id] = .blocked
            }
        }
    }
}

extension AIGuidedWorkflowRun {
    var allRequiredSatisfied: Bool {
        guard let definition else { return false }
        return definition.nodes.allSatisfy { node in
            if !node.required { return true }
            return (nodeStatuses[node.id] ?? .pending).satisfiesDependency
        }
    }

    /// 是否允许 synthesize 收工。
    var allowsSynthesize: Bool {
        phase == .completed || allRequiredSatisfied
    }
}
