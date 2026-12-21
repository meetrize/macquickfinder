import Foundation

/// agentic-research-engine `research` 工具的结构化回包。
struct DeepResearchPacket: Equatable, Codable, Sendable, Identifiable {
    var id: UUID
    var answer: String
    var verifiedClaims: [String]
    var unverifiedClaims: [String]
    var sources: [AIToolSource]
    var trace: String?
    /// CoVe 等为证据一致性，不是世界真值。
    var verificationNote: String

    init(
        id: UUID = UUID(),
        answer: String,
        verifiedClaims: [String] = [],
        unverifiedClaims: [String] = [],
        sources: [AIToolSource] = [],
        trace: String? = nil,
        verificationNote: String? = nil
    ) {
        self.id = id
        self.answer = answer
        self.verifiedClaims = verifiedClaims
        self.unverifiedClaims = unverifiedClaims
        self.sources = sources
        self.trace = trace
        self.verificationNote = verificationNote ?? L10n.AI.WebResearch.coveDisclaimer
    }
}

struct DeepResearchSuggestion: Equatable, Sendable {
    var promptSnapshot: String
    var reason: String
    var confidence: Double
}
