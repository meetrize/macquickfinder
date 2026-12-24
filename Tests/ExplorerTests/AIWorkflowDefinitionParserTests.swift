import Foundation
import Testing
@testable import Explorer

struct AIWorkflowDefinitionParserTests {
    private let sampleJSON = """
    {
      "schemaVersion": 1,
      "title": "本地 HTML 数据页交付",
      "goal": "生成可预览的单文件 HTML",
      "taskFamily": "web_local_html",
      "tags": ["html", "preview"],
      "nodes": [
        {
          "id": "analyze",
          "title": "分析需求",
          "kind": "analyze",
          "required": true,
          "verify": { "type": "judge", "rubric": "目标清晰" }
        },
        {
          "id": "implement",
          "title": "编码实现",
          "kind": "implement",
          "required": true,
          "dependsOn": ["analyze"],
          "actionsHint": ["write"],
          "verify": { "type": "check", "checkIds": ["file_exists"] }
        },
        {
          "id": "preview",
          "title": "预览打开",
          "kind": "verify_runtime",
          "required": true,
          "dependsOn": ["implement"],
          "actionsHint": ["open"],
          "verify": { "type": "check", "checkIds": ["open_status_ok"] }
        },
        {
          "id": "accept",
          "title": "验收收工",
          "kind": "accept",
          "required": true,
          "dependsOn": ["preview"],
          "verify": { "type": "judge_vision_optional", "rubric": "无错误态" },
          "outputs": ["preview_url"]
        }
      ],
      "edges": []
    }
    """

    @Test func parsesAndSynthesizesEdgesFromDependsOn() {
        switch AIWorkflowDefinitionParser.parse(from: sampleJSON) {
        case .success(let def):
            #expect(def.nodes.count == 4)
            #expect(def.edges.count == 3)
            #expect(def.edges.contains(AIWorkflowEdge(from: "analyze", to: "implement")))
            #expect(AIWorkflowDefinitionParser.validate(def) == nil)
        case .failure(let err):
            Issue.record("unexpected failure: \(err)")
        }
    }

    @Test func parsesFencedJSON() {
        let raw = """
        这是规划结果：
        ```json
        \(sampleJSON)
        ```
        """
        switch AIWorkflowDefinitionParser.parse(from: raw) {
        case .success:
            break
        case .failure(let err):
            Issue.record("unexpected failure: \(err)")
        }
    }

    @Test func rejectsMissingDeliveryGate() {
        let json = """
        {
          "schemaVersion": 1,
          "title": "仅分析",
          "goal": "只聊不做",
          "taskFamily": "generic",
          "nodes": [
            { "id": "a", "title": "分析", "kind": "analyze" },
            { "id": "b", "title": "设计", "kind": "design", "dependsOn": ["a"] }
          ]
        }
        """
        switch AIWorkflowDefinitionParser.parse(from: json) {
        case .success:
            Issue.record("expected missingDeliveryGate")
        case .failure(let err):
            #expect(err == .missingDeliveryGate)
        }
    }

    @Test func rejectsUnknownDependency() {
        let json = """
        {
          "schemaVersion": 1,
          "title": "坏依赖",
          "goal": "x",
          "taskFamily": "web_local_html",
          "nodes": [
            { "id": "a", "title": "A", "kind": "analyze" },
            {
              "id": "b",
              "title": "B",
              "kind": "accept",
              "dependsOn": ["missing"]
            }
          ]
        }
        """
        switch AIWorkflowDefinitionParser.parse(from: json) {
        case .success:
            Issue.record("expected unknownDependency")
        case .failure(let err):
            #expect(err == .unknownDependency(node: "b", dep: "missing"))
        }
    }

    @Test func invalidJSONIsDiagnosable() {
        switch AIWorkflowDefinitionParser.parse(from: "{not-json") {
        case .success:
            Issue.record("expected failure")
        case .failure(let err):
            #expect(err.description.hasPrefix("invalid_json:"))
        }
    }

    @Test func projectorMapsToTAPSteps() {
        guard case .success(let def) = AIWorkflowDefinitionParser.parse(from: sampleJSON) else {
            Issue.record("parse failed")
            return
        }
        let statuses: [String: AIWorkflowNodeStatus] = [
            "analyze": .passed,
            "implement": .ready,
            "preview": .pending,
            "accept": .pending,
        ]
        let plan = AIWorkflowTAPProjector.makePlan(
            from: def,
            nodeStatuses: statuses,
            maxRounds: 8
        )
        #expect(plan.kind == .htmlDataViz)
        #expect(plan.steps.count == 4)
        #expect(plan.steps.first { $0.id == "analyze" }?.status == .passed)
        #expect(plan.steps.first { $0.id == "implement" }?.status == .pending)
        #expect(plan.goal == def.goal)
    }

    @Test func runUnlocksReadyAfterApplyDefinition() {
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "demo")
        var run = AIGuidedWorkflowRun(phase: .awaitingUserConfirm, goalHint: "demo")
        run.applyDefinition(def, source: "builtin")
        #expect(run.nodeStatuses["analyze"] == .ready)
        #expect(run.nodeStatuses["implement"] == .pending)
        #expect(run.firstReadyNodeID == "analyze")
    }

    @Test func builtinTemplateValidates() {
        let def = AIWorkflowBuiltinTemplates.webLocalHTML(goal: "目标")
        #expect(AIWorkflowDefinitionParser.validate(def) == nil)
        #expect(!def.edges.isEmpty)
    }
}
