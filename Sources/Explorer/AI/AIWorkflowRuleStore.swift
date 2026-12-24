import Combine
import Foundation

/// 流程规则库：Application Support JSON + 内置只读规则。
@MainActor
final class AIWorkflowRuleStore: ObservableObject {
    static let shared = AIWorkflowRuleStore()

    static let rulesFileName = "workflow-rules.json"
    static let snapshotsFileName = "workflow-run-snapshots.json"
    static let maxSnapshots = 40

    @Published private(set) var rules: [AIWorkflowRule] = []
    @Published private(set) var snapshots: [AIGuidedWorkflowRunSnapshot] = []

    private let fileManager: FileManager
    private let storageURL: URL
    private let snapshotsURL: URL

    init(
        fileManager: FileManager = .default,
        supportDirectory: URL? = nil
    ) {
        self.fileManager = fileManager
        let dir = supportDirectory
            ?? AISupportPaths.applicationSupportDirectory
                .appendingPathComponent("AI", isDirectory: true)
        self.storageURL = dir.appendingPathComponent(Self.rulesFileName)
        self.snapshotsURL = dir.appendingPathComponent(Self.snapshotsFileName)
        ensureDirectory(dir)
        reload()
    }

    // MARK: - List / get

    var activeRules: [AIWorkflowRule] {
        rules.filter { $0.status == .active }
    }

    func rule(id: UUID) -> AIWorkflowRule? {
        rules.first { $0.id == id }
    }

    func match(
        goal: String,
        threshold: Double = 0.25,
        limit: Int = 5
    ) -> [AIWorkflowRuleMatch] {
        AIWorkflowRuleMatcher.rank(
            goal: goal,
            rules: activeRules,
            threshold: threshold,
            limit: limit
        )
    }

    // MARK: - Mutations

    @discardableResult
    func upsert(_ rule: AIWorkflowRule) -> AIWorkflowRule {
        var copy = rule
        copy.updatedAt = Date()
        if let idx = rules.firstIndex(where: { $0.id == copy.id }) {
            // 禁止覆盖内置
            if rules[idx].source == .builtin {
                copy.id = UUID()
                copy.source = .user
                copy.createdAt = Date()
                rules.append(copy)
            } else {
                rules[idx] = copy
            }
        } else {
            rules.append(copy)
        }
        persistRules()
        return copy
    }

    func setEnabled(id: UUID, enabled: Bool) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        guard rules[idx].source != .builtin || enabled else {
            // 内置可禁用，不可删除
            rules[idx].status = .disabled
            rules[idx].updatedAt = Date()
            persistRules()
            return
        }
        rules[idx].status = enabled ? .active : .disabled
        rules[idx].updatedAt = Date()
        persistRules()
    }

    func delete(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        guard rules[idx].source != .builtin else { return }
        rules.remove(at: idx)
        persistRules()
    }

    func rename(id: UUID, title: String) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        guard rules[idx].isEditable else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        rules[idx].title = trimmed
        rules[idx].updatedAt = Date()
        persistRules()
    }

    /// 从成功 Run 导入为用户规则。
    @discardableResult
    func importFromRun(
        _ run: AIGuidedWorkflowRun,
        asUpdateOf existingID: UUID? = nil
    ) -> AIWorkflowRule? {
        guard let definition = run.definition else { return nil }
        guard run.phase == .completed || run.allRequiredSatisfied else { return nil }

        if let existingID, let idx = rules.firstIndex(where: { $0.id == existingID }),
           rules[idx].isEditable {
            var updated = rules[idx]
            updated.definition = definition
            updated.title = definition.title
            updated.goal = definition.goal
            updated.taskFamily = definition.taskFamily
            updated.tags = definition.tags
            updated.fingerprint = TaskFingerprint.from(definition: definition)
            updated.stats.successCount += 1
            updated.stats.lastSuccessAt = Date()
            updated.updatedAt = Date()
            rules[idx] = updated
            persistRules()
            return updated
        }

        let rule = AIWorkflowRule(
            title: definition.title,
            goal: definition.goal,
            taskFamily: definition.taskFamily,
            tags: definition.tags,
            definition: definition,
            source: .learned,
            status: .active,
            stats: AIWorkflowRuleStats(useCount: 0, successCount: 1, lastSuccessAt: Date())
        )
        rules.append(rule)
        persistRules()
        return rule
    }

    @discardableResult
    func importFromSnapshot(_ snapshot: AIGuidedWorkflowRunSnapshot) -> AIWorkflowRule? {
        guard let definition = snapshot.definition else { return nil }
        guard snapshot.phase == .completed else { return nil }
        var run = AIGuidedWorkflowRun(
            id: snapshot.id,
            phase: .completed,
            goalHint: snapshot.goal,
            definition: definition,
            nodeStatuses: snapshot.nodeStatuses,
            startedAt: snapshot.startedAt,
            planSource: snapshot.planSource
        )
        run.phase = .completed
        return importFromRun(run)
    }

    /// 复制内置为用户可编辑副本。
    @discardableResult
    func duplicateAsUserRule(id: UUID) -> AIWorkflowRule? {
        guard let original = rule(id: id) else { return nil }
        var copy = original
        copy.id = UUID()
        copy.source = .user
        copy.status = .active
        copy.title = original.title + " (copy)"
        copy.stats = AIWorkflowRuleStats()
        copy.createdAt = Date()
        copy.updatedAt = Date()
        rules.append(copy)
        persistRules()
        return copy
    }

    func recordUse(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].stats.useCount += 1
        rules[idx].stats.lastUsedAt = Date()
        rules[idx].updatedAt = Date()
        persistRules()
    }

    func recordSuccess(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].stats.successCount += 1
        rules[idx].stats.lastSuccessAt = Date()
        rules[idx].updatedAt = Date()
        persistRules()
    }

    // MARK: - Snapshots

    func appendSnapshot(_ snapshot: AIGuidedWorkflowRunSnapshot) {
        snapshots.insert(snapshot, at: 0)
        if snapshots.count > Self.maxSnapshots {
            snapshots = Array(snapshots.prefix(Self.maxSnapshots))
        }
        persistSnapshots()
    }

    var successfulSnapshots: [AIGuidedWorkflowRunSnapshot] {
        snapshots.filter { $0.phase == .completed && $0.definition != nil }
    }

    // MARK: - Persistence

    func reload() {
        loadRules()
        loadSnapshots()
        seedBuiltinsIfNeeded()
    }

    private func ensureDirectory(_ dir: URL) {
        AISupportPaths.ensureSupportDirectory()
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private func loadRules() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? decoder.decode([AIWorkflowRule].self, from: data)
        else {
            rules = []
            return
        }
        rules = decoded
    }

    private func persistRules() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        // 内置也持久化 status（用户可禁用）；定义仍随 seed 刷新
        guard let data = try? encoder.encode(rules) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    private func loadSnapshots() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: snapshotsURL),
              let decoded = try? decoder.decode([AIGuidedWorkflowRunSnapshot].self, from: data)
        else {
            snapshots = []
            return
        }
        snapshots = decoded
    }

    private func persistSnapshots() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshots) else { return }
        try? data.write(to: snapshotsURL, options: .atomic)
    }

    private func seedBuiltinsIfNeeded() {
        let builtins = Self.makeBuiltinRules()
        var changed = false
        for builtin in builtins {
            if let idx = rules.firstIndex(where: { $0.id == builtin.id }) {
                // 刷新定义，保留用户禁用态与统计
                let status = rules[idx].status
                let stats = rules[idx].stats
                rules[idx] = builtin
                rules[idx].status = status == .disabled ? .disabled : .active
                rules[idx].stats = stats
                changed = true
            } else if !rules.contains(where: {
                $0.source == .builtin && $0.taskFamily == builtin.taskFamily && $0.title == builtin.title
            }) {
                rules.insert(builtin, at: 0)
                changed = true
            }
        }
        if changed { persistRules() }
    }

    /// 稳定 UUID，便于跨安装识别内置规则。
    private static func makeBuiltinRules() -> [AIWorkflowRule] {
        let html = AIWorkflowBuiltinTemplates.webLocalHTML(
            goal: "生成可在预览打开的单文件 HTML，页内无错误文案"
        )
        let htmlID = UUID(uuidString: "A1B2C3D4-E5F6-7890-ABCD-EF1234567890")!
        let htmlRule = AIWorkflowRule(
            id: htmlID,
            title: html.title,
            goal: html.goal,
            taskFamily: html.taskFamily,
            tags: html.tags,
            definition: html,
            source: .builtin,
            notes: "builtin:web_local_html"
        )

        let queryNodes: [AIWorkflowNode] = [
            AIWorkflowNode(id: "probe", title: "本机探测", kind: .test, actionsHint: ["shell"],
                           verify: AIWorkflowVerifySpec(type: .check, checkIds: ["shell_exit_0"])),
            AIWorkflowNode(id: "answer", title: "解读结果", kind: .deliver, dependsOn: ["probe"],
                           verify: AIWorkflowVerifySpec(type: .judge, rubric: "已回答用户问题")),
        ]
        let queryDef = AIWorkflowDefinitionParser.normalized(
            AIWorkflowDefinition(
                title: "本机查询",
                goal: "用 shell 探测并解读结果",
                taskFamily: "local_query",
                tags: ["shell", "query"],
                nodes: queryNodes
            )
        )
        let queryID = UUID(uuidString: "B2C3D4E5-F6A7-8901-BCDE-F12345678901")!
        let queryRule = AIWorkflowRule(
            id: queryID,
            title: queryDef.title,
            goal: queryDef.goal,
            taskFamily: queryDef.taskFamily,
            tags: queryDef.tags,
            definition: queryDef,
            source: .builtin,
            notes: "builtin:local_query"
        )

        return [htmlRule, queryRule]
    }
}
