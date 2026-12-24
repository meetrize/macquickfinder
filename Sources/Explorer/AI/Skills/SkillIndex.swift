import Foundation

/// 本机技能检索：对 name/description/tags/triggers 做分词重叠 + 触发词加权（首版不用 SQLite FTS）。
struct SkillIndex: Sendable {
    private var records: [SkillManifest]

    init(records: [SkillManifest] = []) {
        self.records = records
    }

    var all: [SkillManifest] { records }

    mutating func replaceAll(_ records: [SkillManifest]) {
        self.records = records
    }

    /// 返回按分数降序的 topK；可排除黑名单与仅目录项（可选）。
    func search(
        prompt: String,
        topK: Int = 8,
        blacklist: Set<String> = [],
        includeCatalogOnly: Bool = true,
        chatMode: AIChatMode? = nil
    ) -> [SkillSearchHit] {
        let tokens = Self.tokenize(prompt)
        guard !tokens.isEmpty else { return [] }

        var hits: [SkillSearchHit] = []
        for manifest in records {
            if blacklist.contains(manifest.id) { continue }
            if !includeCatalogOnly, manifest.installState == .catalogOnly { continue }

            var score = Self.score(tokens: tokens, prompt: prompt.lowercased(), manifest: manifest)
            if score <= 0 { continue }
            if let chatMode {
                score *= Self.modeBoost(chatMode: chatMode, category: manifest.category)
            }
            hits.append(SkillSearchHit(manifest: manifest, score: score))
        }

        hits.sort {
            if abs($0.score - $1.score) > 0.001 { return $0.score > $1.score }
            if $0.manifest.priority != $1.manifest.priority {
                return $0.manifest.priority > $1.manifest.priority
            }
            return $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending
        }
        if hits.count > topK {
            return Array(hits.prefix(topK))
        }
        return hits
    }

    // MARK: - Scoring

    static func tokenize(_ text: String) -> [String] {
        let lower = text.lowercased()
        var tokens: [String] = []
        var current = ""
        for ch in lower {
            if ch.isLetter || ch.isNumber || (ch.unicodeScalars.first.map { $0.value > 0x2E80 } ?? false) {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }

        // 中文连续字串再切 2-gram，提升短查询召回。
        var extras: [String] = []
        for token in tokens where token.count >= 2 && token.unicodeScalars.contains(where: { $0.value > 0x2E80 }) {
            let chars = Array(token)
            if chars.count >= 2 {
                for i in 0..<(chars.count - 1) {
                    extras.append(String(chars[i...(i + 1)]))
                }
            }
        }
        return tokens + extras
    }

    static func score(tokens: [String], prompt: String, manifest: SkillManifest) -> Double {
        let blob = manifest.searchBlob
        var score = 0.0

        for trigger in manifest.triggers {
            let t = trigger.lowercased()
            if t.isEmpty { continue }
            if prompt.contains(t) {
                score += 4.0 + Double(min(t.count, 12)) * 0.15
            }
        }

        for tag in manifest.tags {
            let t = tag.lowercased()
            if !t.isEmpty, prompt.contains(t) {
                score += 2.0
            }
        }

        let name = manifest.name.lowercased()
        if prompt.contains(name) {
            score += 5.0
        }

        var overlap = 0
        for token in Set(tokens) {
            guard token.count >= 2 else { continue }
            if blob.contains(token) {
                overlap += 1
                score += token.count >= 4 ? 1.2 : 0.7
            }
        }

        if overlap == 0, score < 3.5 {
            return 0
        }

        score += manifest.priority * 0.05
        if manifest.installState == .catalogOnly {
            score *= 0.85
        }
        return score
    }

    static func modeBoost(chatMode: AIChatMode, category: String) -> Double {
        let cat = category.lowercased()
        switch chatMode {
        case .vision:
            return (cat.contains("vision") || cat.contains("image")) ? 1.25 : 1.0
        case .code:
            return (cat.contains("code") || cat.contains("dev")) ? 1.25 : 1.0
        case .workflow:
            return (cat.contains("web") || cat.contains("html") || cat.contains("workflow")) ? 1.25 : 1.0
        case .analyze, .longContext:
            return (cat.contains("doc") || cat.contains("file")) ? 1.15 : 1.0
        case .ask:
            return 1.0
        }
    }
}
