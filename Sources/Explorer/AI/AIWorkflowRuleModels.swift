import Foundation

/// 流程规则来源。
enum AIWorkflowRuleSource: String, Codable, Sendable, Equatable {
    case builtin
    case learned
    case user
}

/// 流程规则启用态。
enum AIWorkflowRuleStatus: String, Codable, Sendable, Equatable {
    case active
    case disabled
    case draft
}

/// v1 任务指纹：family + 关键词 Jaccard（不做向量检索）。
struct TaskFingerprint: Codable, Sendable, Equatable {
    var taskFamily: String
    var normalizedKeywords: [String]
    var localeHint: String
    /// family + sorted keywords 的稳定哈希（十六进制）。
    var hash: String

    init(taskFamily: String, normalizedKeywords: [String], localeHint: String = "zh") {
        self.taskFamily = taskFamily
        let sorted = Array(Set(normalizedKeywords.map { $0.lowercased() })).sorted()
        self.normalizedKeywords = sorted
        self.localeHint = localeHint
        self.hash = Self.makeHash(family: taskFamily, keywords: sorted)
    }

    static func makeHash(family: String, keywords: [String]) -> String {
        let payload = family.lowercased() + "|" + keywords.joined(separator: ",")
        // 稳定 djb2（跨进程可复现；非加密）。
        var hash: UInt64 = 5381
        for byte in payload.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return String(hash, radix: 16)
    }

    /// 从目标文本与可选 family 构建指纹。
    static func from(goal: String, taskFamily: String? = nil) -> TaskFingerprint {
        let keywords = extractKeywords(from: goal)
        let family = taskFamily?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedFamily: String
        if let family, !family.isEmpty {
            resolvedFamily = family
        } else {
            resolvedFamily = inferFamily(from: goal, keywords: keywords)
        }
        let locale = goal.unicodeScalars.contains(where: {
            (0x4E00...0x9FFF).contains($0.value)
        }) ? "zh" : "en"
        return TaskFingerprint(
            taskFamily: resolvedFamily,
            normalizedKeywords: keywords,
            localeHint: locale
        )
    }

    static func from(definition: AIWorkflowDefinition) -> TaskFingerprint {
        var keywords = extractKeywords(from: definition.goal + " " + definition.title)
        keywords.append(contentsOf: definition.tags.map { $0.lowercased() })
        return TaskFingerprint(
            taskFamily: definition.taskFamily,
            normalizedKeywords: keywords
        )
    }

    /// Jaccard 相似度 0…1。
    func jaccard(with other: TaskFingerprint) -> Double {
        let a = Set(normalizedKeywords)
        let b = Set(other.normalizedKeywords)
        if a.isEmpty && b.isEmpty { return taskFamily == other.taskFamily ? 1 : 0 }
        let inter = a.intersection(b).count
        let union = a.union(b).count
        guard union > 0 else { return 0 }
        return Double(inter) / Double(union)
    }

    private static let stopwords: Set<String> = [
        "一个", "一下", "帮我", "请", "的", "了", "和", "与", "在", "把", "给",
        "a", "an", "the", "to", "for", "of", "and", "with", "please", "me", "my",
    ]

    private static let familyHints: [(family: String, needles: [String])] = [
        ("web_local_html", ["网页", "网站", "html", "htm", "页面", "仪表盘", "dashboard", "图表", "chart"]),
        ("local_query", ["查询", "shell", "磁盘", "df", "统计", "query"]),
        ("web_preview", ["预览", "url", "http", "打开网页"]),
        ("file_mutate", ["重命名", "移动", "复制", "mkdir", "写入文件"]),
        ("script_tool", ["脚本", "script", "自动化"]),
    ]

    static func extractKeywords(from text: String) -> [String] {
        let lower = text.lowercased()
        var tokens: [String] = []
        // 拉丁词
        let latin = lower.split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 && !stopwords.contains($0) }
        tokens.append(contentsOf: latin)
        // 中文双字滑窗 + 显式词典命中
        let dict = [
            "网页", "网站", "页面", "仪表盘", "图表", "部署", "上线", "验收", "交付",
            "预览", "脚本", "查询", "重命名", "html", "dashboard",
        ]
        for word in dict where lower.contains(word) {
            tokens.append(word)
        }
        return Array(Set(tokens)).sorted()
    }

    static func inferFamily(from goal: String, keywords: [String]) -> String {
        let hay = (goal + " " + keywords.joined(separator: " ")).lowercased()
        for hint in familyHints {
            if hint.needles.contains(where: { hay.contains($0) }) {
                return hint.family
            }
        }
        return "generic"
    }
}

struct AIWorkflowRuleStats: Codable, Sendable, Equatable {
    var useCount: Int
    var successCount: Int
    var lastUsedAt: Date?
    var lastSuccessAt: Date?

    init(
        useCount: Int = 0,
        successCount: Int = 0,
        lastUsedAt: Date? = nil,
        lastSuccessAt: Date? = nil
    ) {
        self.useCount = useCount
        self.successCount = successCount
        self.lastUsedAt = lastUsedAt
        self.lastSuccessAt = lastSuccessAt
    }

    var successRate: Double {
        guard useCount > 0 else { return 0 }
        return Double(successCount) / Double(useCount)
    }
}

/// 可复用的流程规则条目。
struct AIWorkflowRule: Identifiable, Codable, Sendable, Equatable {
    var id: UUID
    var schemaVersion: Int
    var title: String
    var goal: String
    var taskFamily: String
    var tags: [String]
    var definition: AIWorkflowDefinition
    var source: AIWorkflowRuleSource
    var status: AIWorkflowRuleStatus
    var fingerprint: TaskFingerprint
    var stats: AIWorkflowRuleStats
    var createdAt: Date
    var updatedAt: Date
    var notes: String?

    init(
        id: UUID = UUID(),
        schemaVersion: Int = 1,
        title: String,
        goal: String,
        taskFamily: String,
        tags: [String] = [],
        definition: AIWorkflowDefinition,
        source: AIWorkflowRuleSource,
        status: AIWorkflowRuleStatus = .active,
        fingerprint: TaskFingerprint? = nil,
        stats: AIWorkflowRuleStats = AIWorkflowRuleStats(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        notes: String? = nil
    ) {
        self.id = id
        self.schemaVersion = schemaVersion
        self.title = title
        self.goal = goal
        self.taskFamily = taskFamily
        self.tags = tags
        self.definition = definition
        self.source = source
        self.status = status
        self.fingerprint = fingerprint ?? TaskFingerprint.from(definition: definition)
        self.stats = stats
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.notes = notes
    }

    var isEditable: Bool { source != .builtin }
}

/// 规则匹配候选（含分数，供 UI 切换）。
struct AIWorkflowRuleMatch: Equatable, Sendable, Identifiable {
    var rule: AIWorkflowRule
    var score: Double
    var familyExact: Bool
    var jaccard: Double

    var id: UUID { rule.id }
}

/// 最近 Run 快照（供导入规则 / 回看）。
struct AIGuidedWorkflowRunSnapshot: Identifiable, Codable, Sendable, Equatable {
    var id: UUID
    var goal: String
    var title: String
    var taskFamily: String
    var phase: AIGuidedWorkflowRunPhase
    var planSource: String?
    var definition: AIWorkflowDefinition?
    var nodeStatuses: [String: AIWorkflowNodeStatus]
    var startedAt: Date
    var finishedAt: Date
    var relatedSessionID: UUID?

    init(from run: AIGuidedWorkflowRun, sessionID: UUID? = nil) {
        id = run.id
        goal = run.goalHint ?? run.definition?.goal ?? ""
        title = run.definition?.title ?? goal
        taskFamily = run.definition?.taskFamily ?? "generic"
        phase = run.phase
        planSource = run.planSource
        definition = run.definition
        nodeStatuses = run.nodeStatuses
        startedAt = run.startedAt
        finishedAt = Date()
        relatedSessionID = sessionID
    }
}

/// 规则检索（指纹 + Jaccard）。
enum AIWorkflowRuleMatcher {
    /// 默认阈值：family 命中时 Jaccard≥0.15，或无 family 时 Jaccard≥threshold。
    static func rank(
        goal: String,
        rules: [AIWorkflowRule],
        threshold: Double = 0.25,
        limit: Int = 5
    ) -> [AIWorkflowRuleMatch] {
        let probe = TaskFingerprint.from(goal: goal)
        var matches: [AIWorkflowRuleMatch] = []
        for rule in rules where rule.status == .active {
            let familyExact = rule.fingerprint.taskFamily == probe.taskFamily
                || rule.taskFamily == probe.taskFamily
            let jaccard = rule.fingerprint.jaccard(with: probe)
            var score = jaccard
            if familyExact { score += 0.35 }
            score += min(0.15, rule.stats.successRate * 0.15)
            if let last = rule.stats.lastUsedAt {
                let days = Date().timeIntervalSince(last) / 86_400
                score += max(0, 0.05 - days * 0.001)
            }
            let pass = familyExact ? (jaccard >= min(threshold, 0.15) || score >= 0.35) : (jaccard >= threshold)
            if pass {
                matches.append(
                    AIWorkflowRuleMatch(
                        rule: rule,
                        score: score,
                        familyExact: familyExact,
                        jaccard: jaccard
                    )
                )
            }
        }
        return matches.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }
}
