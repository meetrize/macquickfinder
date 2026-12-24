import Foundation
import Testing
@testable import Explorer

struct AIGuidedWorkflowGWP15Tests {
    @Test func continuePromptIncludesRubricAndCheckIds() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页静态站互链"),
            source: "builtin"
        )
        let prompt = AIGuidedWorkflowPromptBuilder.continuePrompt(
            run: run,
            nodeID: "accept",
            preamble: "PREAMBLE"
        )
        #expect(prompt.contains("verify.rubric:"))
        #expect(prompt.contains("html_multi_written"))
        #expect(prompt.contains("html_href_signal"))
        #expect(prompt.contains("互链") || prompt.contains("多页") || prompt.contains("链接"))
    }

    @Test func startPromptListsVerifyFields() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.currentNodeID = "implement"
        let prompt = AIGuidedWorkflowPromptBuilder.startPrompt(run: run, preamble: "P")
        #expect(prompt.contains("checkIds="))
        #expect(prompt.contains("rubric="))
        #expect(prompt.contains("file_exists"))
    }

    @Test func builtinAcceptUsesDeterministicHTMLChecks() {
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "index about gallery")
        let accept = def.node(id: "accept")
        #expect(accept?.verify.type == .check)
        #expect(accept?.verify.checkIds.contains("html_multi_written") == true)
        #expect(accept?.verify.checkIds.contains("html_href_signal") == true)
        #expect(accept?.verify.rubric?.isEmpty == false)
    }

    @Test func htmlHrefSignalPassesFromPageLinks() {
        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        <a href="about.html">About</a>
        <a href="gallery.html">Gallery</a>
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        let plan = AITaskAcceptancePlan(goal: "三页", kind: .htmlDataViz, steps: [], round: 1, maxRounds: 8)
        let verdict = AITaskAcceptanceChecks.evaluate(
            .htmlHrefSignal,
            evidence: evidence,
            plan: plan
        )
        guard case .passed = verdict else {
            Issue.record("expected href signal passed, got \(verdict)")
            return
        }
    }

    @Test func htmlMultiWrittenPassesFromReferencedPages() {
        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        Nav: <a href='about.html'>A</a> <a href="gallery.html">G</a>
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        let plan = AITaskAcceptancePlan(goal: "g", kind: .generic, steps: [], round: 1, maxRounds: 4)
        let verdict = AITaskAcceptanceChecks.evaluate(
            .htmlMultiWritten,
            evidence: evidence,
            plan: plan
        )
        guard case .passed(let detail) = verdict else {
            Issue.record("expected multi html passed, got \(verdict)")
            return
        }
        #expect(detail?.contains("about.html") == true)
    }

    @Test func judgeProfileStaticHTMLForMultipageGoal() {
        let plan = AITaskAcceptancePlan(
            goal: "在当前目录搭一个三页静态站点：index.html / about.html / gallery.html",
            kind: .htmlDataViz,
            steps: [
                AITaskAcceptanceStep(id: "accept", title: "验收", check: "judge", status: .pending),
            ],
            round: 1,
            maxRounds: 8,
            acceptanceRubric: "多页互链可用"
        )
        #expect(AITaskAcceptanceJudgeProfile.resolve(plan: plan) == .staticHTML)
        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        <a href="about.html">About</a>
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        let payload = AITaskAcceptanceJudge.makePromptPayload(plan: plan, parsed: parsed)
        #expect(payload.profile == .staticHTML)
        #expect(payload.user.contains("Acceptance rubric"))
        #expect(payload.user.contains("多页互链"))
        #expect(payload.system.contains("static_html") || payload.system.contains("Profile=static_html"))
        #expect(!payload.system.contains("has_data") || payload.system.contains("Do NOT require chart"))
    }

    @Test func judgeProfileDataVizWhenChartGoal() {
        let plan = AITaskAcceptancePlan(
            goal: "做一个 K 线图表可视化页面",
            kind: .htmlDataViz,
            steps: [],
            round: 1,
            maxRounds: 8
        )
        #expect(AITaskAcceptanceJudgeProfile.resolve(plan: plan) == .dataViz)
    }

    @Test func projectorCopiesAcceptRubric() {
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页互链")
        var statuses: [String: AIWorkflowNodeStatus] = [:]
        for n in def.nodes { statuses[n.id] = .pending }
        statuses["accept"] = .verifying
        let plan = AIWorkflowTAPProjector.makePlan(
            from: def,
            nodeStatuses: statuses,
            maxRounds: 8,
            currentNodeID: "accept"
        )
        #expect(plan.acceptanceRubric?.contains("多页") == true || plan.acceptanceRubric?.contains("链接") == true)
    }

    @Test func acceptNodePassesWithHrefEvidence() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "三页静态站"),
            source: "builtin"
        )
        run.nodeStatuses["analyze"] = .passed
        run.nodeStatuses["implement"] = .passed
        run.nodeStatuses["preview"] = .passed
        run.unlockReadyNodes()
        run.currentNodeID = "accept"
        run.nodeStatuses["accept"] = .ready

        let sample = """
        [MeoFind open]
        url: /tmp/index.html
        status: opened_in_preview
        --- page ---
        Home <a href="about.html">About</a> <a href="gallery.html">Gallery</a>
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        _ = AIWorkflowNodeEvaluator.apply(parsed: parsed, to: &run)
        #expect(run.nodeStatuses["accept"] == .passed)
        #expect(run.phase == .completed)
    }

    @Test func plannerSystemPromptMentionsMultipageChecks() {
        let sys = AIWorkflowPlanner.systemPrompt()
        #expect(sys.contains("html_multi_written"))
        #expect(sys.contains("html_href_signal"))
        #expect(sys.contains("Multipage") || sys.contains("互链") || sys.contains("cross-link"))
    }
}
