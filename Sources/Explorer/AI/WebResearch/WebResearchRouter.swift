import Foundation

/// 轻量启发式：是否建议切换到 Deep（不在 Light 执行中途升级）。
enum WebResearchRouter {
    struct Verdict: Equatable, Sendable {
        var needsDeep: Bool
        var confidence: Double
        var reason: String
    }

    /// 高置信阈值：auto 门控静默切 Deep。
    static let autoConfidenceThreshold = 0.8

    static func evaluate(prompt: String) -> Verdict {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 8 else {
            return Verdict(needsDeep: false, confidence: 0, reason: "")
        }

        let lower = text.lowercased()
        var score = 0.0
        var hits: [String] = []

        let strong: [(String, Double)] = [
            ("对比", 0.35), ("比较", 0.3), ("调研", 0.4), ("全面", 0.25),
            ("利弊", 0.35), ("优缺点", 0.35), ("时间线", 0.3), ("交叉验证", 0.45),
            ("深度研究", 0.5), ("深入分析", 0.35),
            ("compare", 0.35), ("comparison", 0.35), ("research", 0.25),
            ("pros and cons", 0.4), ("trade-off", 0.3), ("tradeoff", 0.3),
            ("timeline", 0.3), ("vs ", 0.25), (" versus ", 0.3),
            ("deep dive", 0.4), ("investigate", 0.3),
        ]
        for (token, w) in strong where lower.contains(token) {
            score += w
            hits.append(token.trimmingCharacters(in: .whitespaces))
        }

        // 多实体信号：同时出现多个专有名词倾向的大写词 / 「和/与/vs」
        if lower.contains(" vs ") || lower.contains(" versus ") || text.contains("和") || text.contains("与") {
            score += 0.1
        }
        if text.count > 80 { score += 0.05 }
        if text.count > 160 { score += 0.05 }

        // 明显 Light 事实题：压分
        let lightOnly = ["最新版", "最新版本", "多少钱", "股价", "今天", "天气", "什么是", "who is", "what is", "latest version", "price of"]
        if lightOnly.contains(where: { lower.contains($0) }) && score < 0.45 {
            score *= 0.4
        }

        let confidence = min(1.0, score)
        let needsDeep = confidence >= 0.45
        let reason: String
        if needsDeep {
            let shown = Array(Set(hits)).prefix(3).joined(separator: " · ")
            reason = shown.isEmpty
                ? L10n.AI.WebResearch.deepSuggestReasonGeneric
                : L10n.AI.WebResearch.deepSuggestReason(shown)
        } else {
            reason = ""
        }
        return Verdict(needsDeep: needsDeep, confidence: confidence, reason: reason)
    }
}
