import Foundation

// MARK: - Node vocabulary & status

/// 规划 Schema 允许的节点 kind（约束模型胡写）。
enum AIWorkflowNodeKind: String, Codable, Sendable, CaseIterable, Equatable {
    case analyze
    case design
    case plan
    case implement
    case test
    case verifyRuntime = "verify_runtime"
    case ocrOrVision = "ocr_or_vision"
    case deploy
    case deliver
    case accept
    case humanGate = "human_gate"
}

/// 节点运行时状态（驱动节点图颜色；相对 TAP 扩展了 ready / verifying / blocked）。
enum AIWorkflowNodeStatus: String, Codable, Sendable, Equatable {
    case pending
    case ready
    case running
    case verifying
    case passed
    case failed
    case skipped
    case blocked

    /// 投影到 TAP 步骤状态时的降维（TAP 无 ready/verifying/blocked）。
    var tapStepStatus: AITaskAcceptanceStepStatus {
        switch self {
        case .pending, .ready:
            return .pending
        case .running, .verifying:
            return .running
        case .passed:
            return .passed
        case .failed, .blocked:
            return .failed
        case .skipped:
            return .skipped
        }
    }

    /// 是否算依赖满足（可解锁下游）。
    var satisfiesDependency: Bool {
        self == .passed || self == .skipped
    }
}

/// 节点验证方式。
enum AIWorkflowVerifyType: String, Codable, Sendable, Equatable {
    case none
    case check
    case judge
    case judgeVisionOptional = "judge_vision_optional"
    case human
}

struct AIWorkflowVerifySpec: Codable, Sendable, Equatable {
    var type: AIWorkflowVerifyType
    var checkIds: [String]
    var rubric: String?

    init(
        type: AIWorkflowVerifyType = .none,
        checkIds: [String] = [],
        rubric: String? = nil
    ) {
        self.type = type
        self.checkIds = checkIds
        self.rubric = rubric
    }

    enum CodingKeys: String, CodingKey {
        case type
        case checkIds
        case checkIDs = "check_ids"
        case rubric
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(AIWorkflowVerifyType.self, forKey: .type) ?? .none
        if let ids = try c.decodeIfPresent([String].self, forKey: .checkIds) {
            checkIds = ids
        } else {
            checkIds = try c.decodeIfPresent([String].self, forKey: .checkIDs) ?? []
        }
        rubric = try c.decodeIfPresent(String.self, forKey: .rubric)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(checkIds, forKey: .checkIds)
        try c.encodeIfPresent(rubric, forKey: .rubric)
    }
}

struct AIWorkflowNode: Identifiable, Codable, Sendable, Equatable {
    var id: String
    var title: String
    var kind: AIWorkflowNodeKind
    var required: Bool
    var dependsOn: [String]
    var actionsHint: [String]
    var verify: AIWorkflowVerifySpec
    var outputs: [String]

    init(
        id: String,
        title: String,
        kind: AIWorkflowNodeKind,
        required: Bool = true,
        dependsOn: [String] = [],
        actionsHint: [String] = [],
        verify: AIWorkflowVerifySpec = AIWorkflowVerifySpec(),
        outputs: [String] = []
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.required = required
        self.dependsOn = dependsOn
        self.actionsHint = actionsHint
        self.verify = verify
        self.outputs = outputs
    }

    enum CodingKeys: String, CodingKey {
        case id, title, kind, required, dependsOn, actionsHint, verify, outputs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(AIWorkflowNodeKind.self, forKey: .kind)
        required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? true
        dependsOn = try c.decodeIfPresent([String].self, forKey: .dependsOn) ?? []
        actionsHint = try c.decodeIfPresent([String].self, forKey: .actionsHint) ?? []
        verify = try c.decodeIfPresent(AIWorkflowVerifySpec.self, forKey: .verify) ?? AIWorkflowVerifySpec()
        outputs = try c.decodeIfPresent([String].self, forKey: .outputs) ?? []
    }
}

struct AIWorkflowEdge: Codable, Sendable, Equatable, Hashable {
    var from: String
    var to: String
}

/// 流程定义（模型规划 JSON / 规则库共用）。
struct AIWorkflowDefinition: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var title: String
    var goal: String
    var taskFamily: String
    var tags: [String]
    var nodes: [AIWorkflowNode]
    var edges: [AIWorkflowEdge]

    init(
        schemaVersion: Int = AIWorkflowDefinition.currentSchemaVersion,
        title: String,
        goal: String,
        taskFamily: String,
        tags: [String] = [],
        nodes: [AIWorkflowNode],
        edges: [AIWorkflowEdge] = []
    ) {
        self.schemaVersion = schemaVersion
        self.title = title
        self.goal = goal
        self.taskFamily = taskFamily
        self.tags = tags
        self.nodes = nodes
        self.edges = edges
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, title, goal, taskFamily, tags, nodes, edges
        case task_family
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? AIWorkflowDefinition.currentSchemaVersion
        title = try c.decode(String.self, forKey: .title)
        goal = try c.decode(String.self, forKey: .goal)
        if let family = try c.decodeIfPresent(String.self, forKey: .taskFamily) {
            taskFamily = family
        } else {
            taskFamily = try c.decodeIfPresent(String.self, forKey: .task_family) ?? ""
        }
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        nodes = try c.decode([AIWorkflowNode].self, forKey: .nodes)
        edges = try c.decodeIfPresent([AIWorkflowEdge].self, forKey: .edges) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(title, forKey: .title)
        try c.encode(goal, forKey: .goal)
        try c.encode(taskFamily, forKey: .taskFamily)
        try c.encode(tags, forKey: .tags)
        try c.encode(nodes, forKey: .nodes)
        try c.encode(edges, forKey: .edges)
    }

    var nodeIDs: Set<String> { Set(nodes.map(\.id)) }

    func node(id: String) -> AIWorkflowNode? {
        nodes.first { $0.id == id }
    }
}

// MARK: - Run state machine

/// 引导式流程 Run 阶段（见设计 §6.1）。
enum AIGuidedWorkflowRunPhase: String, Codable, Sendable, Equatable {
    case idle
    case planning
    case awaitingUserConfirm = "awaiting_user_confirm"
    case running
    case verifying
    case repairLoop = "repair_loop"
    case completed
    case exhausted
    case cancelled

    /// 仍占用「强制验收」会话态。
    var keepsForcedAcceptance: Bool {
        switch self {
        case .idle, .cancelled:
            return false
        case .planning, .awaitingUserConfirm, .running, .verifying, .repairLoop, .completed, .exhausted:
            return true
        }
    }
}

/// 单节点执行轨迹（门禁快照 + 提示/证据/Judge；供详情面板，GWP-16）。
struct AIWorkflowNodeTrace: Equatable, Codable, Sendable {
    var nodeId: String
    var updatedAt: Date
    var verifyType: String
    var rubric: String?
    var checkIds: [String]
    var actionsHint: [String]
    var lastWirePrompt: String?
    var lastAssistantExcerpt: String?
    var relatedMessageIDs: [UUID]
    var lastCheckResults: [AIWorkflowCheckTrace]
    var lastEvidenceExcerpt: String?
    var lastJudgeStatus: String?
    var lastJudgeReason: String?
    var lastJudgeRawJSON: String?
    var forcePassed: Bool

    init(
        nodeId: String,
        updatedAt: Date = Date(),
        verifyType: String = "none",
        rubric: String? = nil,
        checkIds: [String] = [],
        actionsHint: [String] = [],
        lastWirePrompt: String? = nil,
        lastAssistantExcerpt: String? = nil,
        relatedMessageIDs: [UUID] = [],
        lastCheckResults: [AIWorkflowCheckTrace] = [],
        lastEvidenceExcerpt: String? = nil,
        lastJudgeStatus: String? = nil,
        lastJudgeReason: String? = nil,
        lastJudgeRawJSON: String? = nil,
        forcePassed: Bool = false
    ) {
        self.nodeId = nodeId
        self.updatedAt = updatedAt
        self.verifyType = verifyType
        self.rubric = rubric
        self.checkIds = checkIds
        self.actionsHint = actionsHint
        self.lastWirePrompt = lastWirePrompt
        self.lastAssistantExcerpt = lastAssistantExcerpt
        self.relatedMessageIDs = relatedMessageIDs
        self.lastCheckResults = lastCheckResults
        self.lastEvidenceExcerpt = lastEvidenceExcerpt
        self.lastJudgeStatus = lastJudgeStatus
        self.lastJudgeReason = lastJudgeReason
        self.lastJudgeRawJSON = lastJudgeRawJSON
        self.forcePassed = forcePassed
    }

    static let maxPromptChars = 4000
    static let maxExcerptChars = 2000
    static let maxJudgeRawChars = 1500

    static func truncate(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "…"
    }

    static func gateSnapshot(from node: AIWorkflowNode) -> AIWorkflowNodeTrace {
        AIWorkflowNodeTrace(
            nodeId: node.id,
            verifyType: node.verify.type.rawValue,
            rubric: node.verify.rubric,
            checkIds: node.verify.checkIds,
            actionsHint: node.actionsHint
        )
    }
}

struct AIWorkflowCheckTrace: Equatable, Codable, Sendable {
    var checkId: String
    var verdict: String
    var detail: String?
}

/// 引导式流程一次运行。
///
/// **与 TAP 的投影策略（GWP-04）**
/// - TAP（`AITaskAcceptancePlan`）仍是 Check / Judge / Vision / repair 的验收引擎，不另造判定。
/// - Run 持有完整 `definition` + 每节点 `nodeStatuses`；需要挂接现有续跑路径时，用
///   `AIWorkflowTAPProjector.makePlan` 生成/刷新投影 Plan（节点 → TAP step，状态降维见
///   `AIWorkflowNodeStatus.tapStepStatus`）。
/// - GWP-06 起由调度器在节点推进时双向同步；在此之前 `activeAcceptancePlan` 仍可按本机结果被动创建。
struct AIGuidedWorkflowRun: Equatable, Codable, Sendable, Identifiable {
    var id: UUID
    var phase: AIGuidedWorkflowRunPhase
    var goalHint: String?
    var definition: AIWorkflowDefinition?
    /// 与 definition.nodes[].id 对齐的运行时状态。
    var nodeStatuses: [String: AIWorkflowNodeStatus]
    /// 每节点 Trace（说明/状态/结果面板数据源）。
    var traces: [String: AIWorkflowNodeTrace]
    var currentNodeID: String?
    var startedAt: Date
    var updatedAt: Date
    /// 规划来源标签（规则库 id / online / builtin）。
    var planSource: String?
    /// 暂停自动续跑（GWP-18；此处预留字段避免二次改模型）。
    var pauseAutoContinue: Bool

    init(
        id: UUID = UUID(),
        phase: AIGuidedWorkflowRunPhase = .planning,
        goalHint: String? = nil,
        definition: AIWorkflowDefinition? = nil,
        nodeStatuses: [String: AIWorkflowNodeStatus] = [:],
        traces: [String: AIWorkflowNodeTrace] = [:],
        currentNodeID: String? = nil,
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        planSource: String? = nil,
        pauseAutoContinue: Bool = false
    ) {
        self.id = id
        self.phase = phase
        self.goalHint = goalHint
        self.definition = definition
        self.nodeStatuses = nodeStatuses
        self.traces = traces
        self.currentNodeID = currentNodeID
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.planSource = planSource
        self.pauseAutoContinue = pauseAutoContinue
    }

    mutating func applyDefinition(_ definition: AIWorkflowDefinition, source: String?) {
        self.definition = definition
        self.planSource = source
        var statuses: [String: AIWorkflowNodeStatus] = [:]
        var nextTraces: [String: AIWorkflowNodeTrace] = [:]
        for node in definition.nodes {
            statuses[node.id] = .pending
            nextTraces[node.id] = .gateSnapshot(from: node)
        }
        self.nodeStatuses = statuses
        self.traces = nextTraces
        self.currentNodeID = nil
        self.pauseAutoContinue = false
        self.updatedAt = Date()
        unlockReadyNodes()
    }

    mutating func upsertTrace(nodeId: String, _ mutate: (inout AIWorkflowNodeTrace) -> Void) {
        var trace = traces[nodeId] ?? AIWorkflowNodeTrace(nodeId: nodeId)
        mutate(&trace)
        trace.updatedAt = Date()
        traces[nodeId] = trace
        updatedAt = Date()
    }

    mutating func recordWirePrompt(nodeId: String, prompt: String) {
        upsertTrace(nodeId: nodeId) { trace in
            trace.lastWirePrompt = AIWorkflowNodeTrace.truncate(prompt, limit: AIWorkflowNodeTrace.maxPromptChars)
        }
    }

    mutating func recordAssistantReply(nodeId: String, excerpt: String, messageID: UUID?) {
        upsertTrace(nodeId: nodeId) { trace in
            trace.lastAssistantExcerpt = AIWorkflowNodeTrace.truncate(
                excerpt,
                limit: AIWorkflowNodeTrace.maxExcerptChars
            )
            if let messageID, !trace.relatedMessageIDs.contains(messageID) {
                trace.relatedMessageIDs.append(messageID)
            }
        }
    }

    mutating func recordJudge(
        nodeId: String,
        status: String,
        reason: String?,
        rawJSON: String? = nil
    ) {
        upsertTrace(nodeId: nodeId) { trace in
            trace.lastJudgeStatus = status
            trace.lastJudgeReason = reason
            trace.lastJudgeRawJSON = AIWorkflowNodeTrace.truncate(
                rawJSON,
                limit: AIWorkflowNodeTrace.maxJudgeRawChars
            )
        }
    }

    mutating func recordForcePassed(nodeId: String) {
        upsertTrace(nodeId: nodeId) { trace in
            trace.forcePassed = true
            trace.lastJudgeStatus = "force_passed"
            trace.lastJudgeReason = "user_force_pass"
        }
    }

    /// 按 dependsOn 将可执行节点标为 ready（v1 调度仍串行取第一个 ready）。
    /// 含 `blocked`：上游曾失败后下游被挡住，上游修好通过后必须解冻，否则会卡在 blocked。
    mutating func unlockReadyNodes() {
        guard let definition else { return }
        for node in definition.nodes {
            let current = nodeStatuses[node.id] ?? .pending
            guard current == .pending || current == .ready || current == .blocked else { continue }
            let depsOK = node.dependsOn.allSatisfy { dep in
                (nodeStatuses[dep] ?? .pending).satisfiesDependency
            }
            if depsOK {
                nodeStatuses[node.id] = .ready
            } else if current == .blocked {
                // 依赖仍未满足：保持 blocked，避免误标 ready。
                continue
            } else {
                nodeStatuses[node.id] = .pending
            }
        }
        updatedAt = Date()
    }

    var firstReadyNodeID: String? {
        guard let definition else { return nil }
        return definition.nodes.first { (nodeStatuses[$0.id] ?? .pending) == .ready }?.id
    }
}

// MARK: - Parse / validate

enum AIWorkflowDefinitionError: Error, Equatable, CustomStringConvertible {
    case emptyJSON
    case invalidJSON(String)
    case unsupportedSchemaVersion(Int)
    case missingField(String)
    case emptyNodes
    case duplicateNodeID(String)
    case unknownNodeKind(String)
    case unknownDependency(node: String, dep: String)
    case unknownEdgeEndpoint(String)
    case missingDeliveryGate
    case tooManyNodes(Int)
    case tooFewNodes(Int)

    var description: String {
        switch self {
        case .emptyJSON:
            return "empty_json"
        case .invalidJSON(let detail):
            return "invalid_json:\(detail)"
        case .unsupportedSchemaVersion(let v):
            return "unsupported_schema_version:\(v)"
        case .missingField(let name):
            return "missing_field:\(name)"
        case .emptyNodes:
            return "empty_nodes"
        case .duplicateNodeID(let id):
            return "duplicate_node_id:\(id)"
        case .unknownNodeKind(let raw):
            return "unknown_node_kind:\(raw)"
        case .unknownDependency(let node, let dep):
            return "unknown_dependency:\(node)->\(dep)"
        case .unknownEdgeEndpoint(let id):
            return "unknown_edge_endpoint:\(id)"
        case .missingDeliveryGate:
            return "missing_delivery_gate"
        case .tooManyNodes(let n):
            return "too_many_nodes:\(n)"
        case .tooFewNodes(let n):
            return "too_few_nodes:\(n)"
        }
    }
}

enum AIWorkflowDefinitionParser {
    static let minNodes = 2
    static let maxNodes = 12

    /// 从模型输出解析：支持裸 JSON 或 ```json fenced block。
    static func parse(from raw: String) -> Result<AIWorkflowDefinition, AIWorkflowDefinitionError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.emptyJSON) }
        let jsonText = extractJSONObject(from: trimmed) ?? trimmed
        guard let data = jsonText.data(using: .utf8) else {
            return .failure(.invalidJSON("utf8"))
        }
        do {
            let def = try JSONDecoder().decode(AIWorkflowDefinition.self, from: data)
            if let err = validate(def) {
                return .failure(err)
            }
            return .success(normalized(def))
        } catch {
            return .failure(.invalidJSON(String(describing: error)))
        }
    }

    static func validate(_ definition: AIWorkflowDefinition) -> AIWorkflowDefinitionError? {
        if definition.schemaVersion < 1 || definition.schemaVersion > AIWorkflowDefinition.currentSchemaVersion {
            return .unsupportedSchemaVersion(definition.schemaVersion)
        }
        if definition.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .missingField("title")
        }
        if definition.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .missingField("goal")
        }
        if definition.taskFamily.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .missingField("taskFamily")
        }
        if definition.nodes.isEmpty {
            return .emptyNodes
        }
        if definition.nodes.count < minNodes {
            return .tooFewNodes(definition.nodes.count)
        }
        if definition.nodes.count > maxNodes {
            return .tooManyNodes(definition.nodes.count)
        }

        var seen = Set<String>()
        for node in definition.nodes {
            if !seen.insert(node.id).inserted {
                return .duplicateNodeID(node.id)
            }
        }
        let ids = definition.nodeIDs
        for node in definition.nodes {
            for dep in node.dependsOn where !ids.contains(dep) {
                return .unknownDependency(node: node.id, dep: dep)
            }
        }
        for edge in definition.edges {
            if !ids.contains(edge.from) { return .unknownEdgeEndpoint(edge.from) }
            if !ids.contains(edge.to) { return .unknownEdgeEndpoint(edge.to) }
        }

        let hasGate = definition.nodes.contains {
            $0.kind == .verifyRuntime || $0.kind == .accept || $0.kind == .deliver
        }
        if !hasGate {
            return .missingDeliveryGate
        }
        return nil
    }

    /// 缺 edges 时按 dependsOn 补边；保证稳定。
    static func normalized(_ definition: AIWorkflowDefinition) -> AIWorkflowDefinition {
        var copy = definition
        if copy.edges.isEmpty {
            var edges: [AIWorkflowEdge] = []
            for node in copy.nodes {
                for dep in node.dependsOn {
                    edges.append(AIWorkflowEdge(from: dep, to: node.id))
                }
            }
            copy.edges = edges
        }
        return copy
    }

    private static func extractJSONObject(from text: String) -> String? {
        if let fenced = firstFencedJSON(in: text) {
            return fenced
        }
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") ,
              start < end else { return nil }
        return String(text[start...end])
    }

    private static func firstFencedJSON(in text: String) -> String? {
        let markers = ["```json", "```JSON", "```"]
        for marker in markers {
            guard let open = text.range(of: marker) else { continue }
            let after = text[open.upperBound...]
            guard let close = after.range(of: "```") else { continue }
            let body = after[..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if body.hasPrefix("{") { return body }
        }
        return nil
    }
}

// MARK: - TAP projection

/// 将流程定义投影为 TAP Plan，复用现有验收 UI / Judge 路径。
enum AIWorkflowTAPProjector {
    static func makePlan(
        from definition: AIWorkflowDefinition,
        nodeStatuses: [String: AIWorkflowNodeStatus],
        maxRounds: Int,
        relatedAssistantMessageID: UUID? = nil,
        currentNodeID: String? = nil
    ) -> AITaskAcceptancePlan {
        let kind = mapTaskFamily(definition.taskFamily)
        let steps: [AITaskAcceptanceStep] = definition.nodes.map { node in
            let status = (nodeStatuses[node.id] ?? .pending).tapStepStatus
            let check: String = {
                if !node.verify.checkIds.isEmpty {
                    return node.verify.checkIds.joined(separator: ",")
                }
                switch node.verify.type {
                case .judge, .judgeVisionOptional:
                    return "judge"
                case .human:
                    return "human_gate"
                case .check, .none:
                    return node.kind.rawValue
                }
            }()
            return AITaskAcceptanceStep(
                id: node.id,
                title: node.title,
                check: check,
                status: status
            )
        }
        let rubricNode = definition.node(id: currentNodeID ?? "")
            ?? definition.nodes.first(where: {
                let st = nodeStatuses[$0.id] ?? .pending
                return st == .verifying || st == .running || st == .failed || st == .ready
            })
            ?? definition.nodes.last(where: { $0.kind == .accept || $0.kind == .deliver })
        return AITaskAcceptancePlan(
            goal: definition.goal,
            kind: kind,
            steps: steps,
            round: 1,
            maxRounds: maxRounds,
            relatedAssistantMessageID: relatedAssistantMessageID,
            acceptanceRubric: rubricNode?.verify.rubric
        )
    }

    static func mapTaskFamily(_ family: String) -> AITaskAcceptanceKind {
        switch family.lowercased() {
        case "web_local_html", "html_data_viz", "html":
            return .htmlDataViz
        case "local_query", "query":
            return .localQuery
        case "web_preview", "preview":
            return .webPreview
        case "file_mutate", "mutate":
            return .fileMutate
        case "script_tool", "script":
            return .scriptTool
        default:
            return .generic
        }
    }
}

// MARK: - Builtin fallback template (planner failure path)

enum AIWorkflowBuiltinTemplates {
    /// 与 TAP html_data_viz 对齐的最小可交付流程（规划失败降级用）。
    static func webLocalHTML(goal: String) -> AIWorkflowDefinition {
        let nodes: [AIWorkflowNode] = [
            AIWorkflowNode(
                id: "analyze",
                title: "分析需求",
                kind: .analyze,
                verify: AIWorkflowVerifySpec(type: .none, rubric: "已明确交付物与数据形态")
            ),
            AIWorkflowNode(
                id: "implement",
                title: "编码实现",
                kind: .implement,
                dependsOn: ["analyze"],
                actionsHint: ["write"],
                verify: AIWorkflowVerifySpec(type: .check, checkIds: ["file_exists"])
            ),
            AIWorkflowNode(
                id: "preview",
                title: "预览打开",
                kind: .verifyRuntime,
                dependsOn: ["implement"],
                actionsHint: ["open"],
                // 静态站页文常为空/弱：勿绑 page_text_not_match，否则 inconclusive → Judge → judge_unavailable 假失败。
                verify: AIWorkflowVerifySpec(
                    type: .check,
                    checkIds: ["open_status_ok"],
                    rubric: "预览成功打开交付页"
                )
            ),
            AIWorkflowNode(
                id: "accept",
                title: "验收收工",
                kind: .accept,
                dependsOn: ["preview"],
                actionsHint: ["shell", "open"],
                verify: AIWorkflowVerifySpec(
                    type: .check,
                    checkIds: ["html_multi_written", "html_href_signal"],
                    rubric: "交付物齐全、预览无错误态；若目标含多页则页面间应有可用链接（可用 shell 扫 href 或再 open 各页）"
                ),
                outputs: ["preview_url"]
            ),
        ]
        return AIWorkflowDefinitionParser.normalized(
            AIWorkflowDefinition(
                title: "本地 HTML 交付",
                goal: goal,
                taskFamily: "web_local_html",
                tags: ["html", "preview"],
                nodes: nodes
            )
        )
    }
}
