import Foundation

/// 轻量检索级联中的一层。
enum WebResearchCascadeLayer: String, Codable, Sendable, CaseIterable {
    case fastPath
    case yuanbao
    case openWebSearch
    case tinySearch
    case appRecovery

    var title: String {
        switch self {
        case .fastPath: return L10n.AI.WebResearch.pathDirectURL
        case .yuanbao: return L10n.AI.WebResearch.pathYuanbao
        case .openWebSearch: return L10n.AI.WebResearch.pathOpenWebSearch
        case .tinySearch: return L10n.AI.WebResearch.pathTinySearch
        case .appRecovery: return L10n.AI.WebResearch.pathAppRecovery
        }
    }
}

enum WebResearchPathOutcome: String, Codable, Sendable {
    case skipped
    case failed
    case success
}

struct WebResearchPathStep: Equatable, Codable, Sendable {
    var layer: WebResearchCascadeLayer
    var outcome: WebResearchPathOutcome
    /// 短说明，如「现货黄金 hf_XAU」「空结果」。
    var detail: String?

    init(layer: WebResearchCascadeLayer, outcome: WebResearchPathOutcome, detail: String? = nil) {
        self.layer = layer
        self.outcome = outcome
        self.detail = detail
    }
}

/// 单次工具调用的检索路径（供 UI 展示「怎么查到的」）。
struct WebResearchPathTrace: Equatable, Codable, Sendable, Identifiable {
    var id: String
    var tool: String
    var steps: [WebResearchPathStep]
    var winner: WebResearchCascadeLayer?

    init(
        id: String = UUID().uuidString,
        tool: String,
        steps: [WebResearchPathStep],
        winner: WebResearchCascadeLayer? = nil
    ) {
        self.id = id
        self.tool = tool
        self.steps = steps
        self.winner = winner ?? steps.last(where: { $0.outcome == .success })?.layer
    }

    /// 紧凑摘要：元宝✓ → open-websearch → …
    var compactSummary: String {
        let arrow = " → "
        let parts = steps.map { step -> String in
            let mark: String
            switch step.outcome {
            case .success: mark = "✓"
            case .failed: mark = "✗"
            case .skipped: mark = "·"
            }
            return "\(step.layer.title)\(mark)"
        }
        var line = parts.joined(separator: arrow)
        if let winner {
            line += "  ·  \(L10n.AI.WebResearch.pathHit): \(winner.title)"
        }
        return line
    }

    mutating func append(_ step: WebResearchPathStep) {
        steps.append(step)
        if step.outcome == .success {
            winner = step.layer
        }
    }

    static func merging(_ traces: [WebResearchPathTrace]) -> [WebResearchPathTrace] {
        traces
    }
}

/// 可变建造器（级联内部用）。
struct WebResearchPathBuilder {
    var tool: String
    var steps: [WebResearchPathStep] = []

    mutating func skip(_ layer: WebResearchCascadeLayer, detail: String? = nil) {
        steps.append(.init(layer: layer, outcome: .skipped, detail: detail))
    }

    mutating func fail(_ layer: WebResearchCascadeLayer, detail: String? = nil) {
        steps.append(.init(layer: layer, outcome: .failed, detail: detail))
    }

    mutating func succeed(_ layer: WebResearchCascadeLayer, detail: String? = nil) {
        steps.append(.init(layer: layer, outcome: .success, detail: detail))
    }

    func build() -> WebResearchPathTrace {
        WebResearchPathTrace(tool: tool, steps: steps)
    }
}
