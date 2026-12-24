import Foundation
import Testing
@testable import Explorer

struct AIGuidedWorkflowJudgeUnavailableTests {
    @Test func shellLinkVerifyPassesWithoutHrefLiteral() {
        let sample = """
        [MeoFind shell]
        status: ok
        exit: 0
        --- output ---
        pages=['index.html','about.html','gallery.html']
        all_ok=True
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        #expect(AITaskAcceptanceChecks.shellLinkVerifyLooksOK(evidence))
        let plan = AITaskAcceptancePlan(goal: "三页", kind: .htmlDataViz, steps: [], round: 1, maxRounds: 8)
        let href = AITaskAcceptanceChecks.evaluate(.htmlHrefSignal, evidence: evidence, plan: plan)
        let multi = AITaskAcceptanceChecks.evaluate(.htmlMultiWritten, evidence: evidence, plan: plan)
        guard case .passed = href else {
            Issue.record("href expected passed, got \(href)")
            return
        }
        guard case .passed = multi else {
            Issue.record("multi expected passed, got \(multi)")
            return
        }
    }

    @Test func acceptPassesOnShellLinkVerifyWithoutJudge() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页静态站互链"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.nodeStatuses["preview"] = .passed
        run.unlockReadyNodes()
        run.currentNodeID = "accept"
        run.nodeStatuses["accept"] = .ready

        let sample = """
        [MeoFind shell]
        status: ok
        exit: 0
        --- output ---
        Checking index.html about.html gallery.html
        all_ok = True
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        _ = AIWorkflowNodeEvaluator.apply(parsed: parsed, to: &run)
        #expect(run.nodeStatuses["accept"] == .passed)
        #expect(run.phase == .completed)
    }

    @Test func previewOnlyNeedsOpenStatusOK() {
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g")
        #expect(def.node(id: "preview")?.verify.checkIds == ["open_status_ok"])
        #expect(!(def.node(id: "preview")?.verify.checkIds.contains("page_text_not_match") ?? true))
    }

    @Test func judgeUnavailableSoftPassesStaticHTML() {
        let plan = AITaskAcceptancePlan(
            goal: "三页静态站点 index about gallery",
            kind: .htmlDataViz,
            steps: [
                AITaskAcceptanceStep(id: "accept", title: "验收", check: "judge", status: .pending),
            ],
            round: 1,
            maxRounds: 8,
            acceptanceRubric: "多页互链"
        )
        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        Home
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        let profile = AITaskAcceptanceJudgeProfile.resolve(plan: plan)
        #expect(profile == .staticHTML)
        #expect(
            AITaskAcceptanceJudge.softCompleteWhenJudgeUnavailable(
                plan: plan,
                parsed: parsed,
                profile: profile
            )
        )
    }

    @Test func previewOpenOKSoftPassesWhenChecksInconclusive() {
        var run = AIGuidedWorkflowRun(phase: .running)
        // 旧模板残留：open + page_text；空页文时 soft pass
        var def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g")
        if let idx = def.nodes.firstIndex(where: { $0.id == "preview" }) {
            var node = def.nodes[idx]
            node = AIWorkflowNode(
                id: node.id,
                title: node.title,
                kind: node.kind,
                required: node.required,
                dependsOn: node.dependsOn,
                actionsHint: node.actionsHint,
                verify: AIWorkflowVerifySpec(
                    type: .check,
                    checkIds: ["open_status_ok", "page_text_not_match"]
                ),
                outputs: node.outputs
            )
            def.nodes[idx] = node
        }
        def = AIWorkflowDefinitionParser.normalized(def)
        run.applyDefinition(def, source: "test")
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.unlockReadyNodes()
        run.currentNodeID = "preview"
        run.nodeStatuses["preview"] = .ready

        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        _ = AIWorkflowNodeEvaluator.apply(parsed: parsed, to: &run)
        #expect(run.nodeStatuses["preview"] == .passed)
    }
}
