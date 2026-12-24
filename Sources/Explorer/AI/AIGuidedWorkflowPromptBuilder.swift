import Foundation

/// 引导式流程执行提示构造（可单测；GWP-15 起强制带上 verify 门禁字段）。
enum AIGuidedWorkflowPromptBuilder {
    static func startPrompt(run: AIGuidedWorkflowRun, preamble: String) -> String {
        guard let definition = run.definition else {
            return run.goalHint ?? ""
        }
        let nodeLines = definition.nodes.map { node in
            let st = run.nodeStatuses[node.id]?.rawValue ?? "pending"
            let deps = node.dependsOn.isEmpty ? "-" : node.dependsOn.joined(separator: ",")
            return "- \(node.id) [\(node.kind.rawValue)] \(node.title) status=\(st) dependsOn=\(deps) \(verifyLine(node.verify))"
        }.joined(separator: "\n")
        let current = run.currentNodeID ?? run.firstReadyNodeID ?? definition.nodes.first?.id ?? ""
        let currentNode = definition.node(id: current)
        let currentKind = currentNode?.kind.rawValue ?? ""
        return """
        \(preamble)

        ## Goal
        \(definition.goal)

        ## Workflow nodes
        \(nodeLines)

        ## Current node (do this step only; do not claim later steps done)
        \(current) (\(currentKind))
        \(currentNode.map { nodeDetailBlock($0) } ?? "")

        ## Rules
        1. Prefer meofind-actions for file/preview work (write/open/shell).
        2. For analyze/design/plan nodes: finish the analysis in THIS reply. Do NOT say you are waiting for verification — the app advances automatically after your reply.
        3. For implement/verify/accept nodes: emit meofind-actions in this reply when files/preview/shell checks are required; honor verify.rubric and checkIds.
        4. When all required nodes pass, summarize deliverables (e.g. file URL).
        """
    }

    static func continuePrompt(run: AIGuidedWorkflowRun, nodeID: String, preamble: String) -> String {
        let definition = run.definition
        let node = definition?.node(id: nodeID)
        let title = node?.title ?? nodeID
        let kind = node?.kind.rawValue ?? ""
        let goal = definition?.goal ?? run.goalHint ?? ""
        return """
        \(preamble)

        ## Goal
        \(goal)

        ## Advance
        Previous conversational node is verified. Continue with the next node only.

        ## Current node
        \(nodeID) [\(kind)] \(title)
        \(node.map { nodeDetailBlock($0) } ?? "actionsHint: (none)\nverify: (none)")

        ## Rules
        1. Do only this node.
        2. If this node needs files/preview/shell checks, output ```meofind-actions` now (write/open/shell as needed).
        3. Satisfy verify.rubric and listed checkIds; for multipage HTML prefer writing all pages then proving href links (shell or open).
        4. Do not re-do completed upstream analysis at length.
        """
    }

    static func verifyLine(_ verify: AIWorkflowVerifySpec) -> String {
        let checks = verify.checkIds.isEmpty ? "-" : verify.checkIds.joined(separator: ",")
        let rubric = (verify.rubric ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rubricPart = rubric.isEmpty ? "-" : rubric
        return "verify=\(verify.type.rawValue) checkIds=\(checks) rubric=\(rubricPart)"
    }

    private static func nodeDetailBlock(_ node: AIWorkflowNode) -> String {
        let hints = node.actionsHint.joined(separator: ", ")
        let checks = node.verify.checkIds.joined(separator: ", ")
        let rubric = (node.verify.rubric ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        actionsHint: \(hints.isEmpty ? "(none)" : hints)
        verify.type: \(node.verify.type.rawValue)
        verify.checkIds: \(checks.isEmpty ? "(none)" : checks)
        verify.rubric: \(rubric.isEmpty ? "(none)" : rubric)
        """
    }
}
