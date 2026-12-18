import Foundation

/// 技能匹配模式（设置 → AI → Skills）。
enum SkillMatchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case suggest
    case auto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return L10n.Settings.AI.skillMatchOff
        case .suggest: return L10n.Settings.AI.skillMatchSuggest
        case .auto: return L10n.Settings.AI.skillMatchAuto
        }
    }
}

/// 安装态：内置 / 本机已装 / 仅目录元数据（未下载正文）。
enum SkillInstallState: String, Codable, Sendable {
    case builtin
    case installed
    case catalogOnly = "catalog_only"
}

/// 磁盘 `manifest.json` + 目录索引条目。
struct SkillManifest: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var slug: String
    var name: String
    var description: String
    var category: String
    var tags: [String]
    var triggers: [String]
    /// 官方/精选加权，越大越优先。
    var priority: Double
    var version: String
    var source: String
    var installState: SkillInstallState
    var updatedAt: Date
    /// SkillHub 下载用 slug（可与 id 相同）。
    var hubSlug: String?
    /// SkillHub 详情/主页（可选；缺省时用 `https://skillhub.cn/skills/{slug}`）。
    var homepage: String? = nil

    var searchBlob: String {
        ([name, description, category] + tags + triggers)
            .joined(separator: " ")
            .lowercased()
    }

    /// 供用户在浏览器查看技能介绍；内置技能无链接。
    var hubPageURL: URL? {
        if let homepage, let url = Self.browserFacingHubURL(from: homepage) {
            return url
        }
        let slug = (hubSlug ?? self.slug).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !slug.isEmpty else { return nil }
        let fromHub = source.localizedCaseInsensitiveContains("skillhub")
            || installState == .catalogOnly
            || (hubSlug?.isEmpty == false)
        guard fromHub else { return nil }
        return URL(string: "https://skillhub.cn/skills/\(slug)")
    }

    /// `api.skillhub.cn/...` → `skillhub.cn/...`，便于打开人读介绍页。
    static func browserFacingHubURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else { return nil }
        if let host = components.host?.lowercased(), host == "api.skillhub.cn" {
            components.host = "skillhub.cn"
        }
        return components.url
    }
}

/// 检索命中。
struct SkillSearchHit: Equatable, Sendable, Identifiable {
    var id: String { manifest.id }
    var manifest: SkillManifest
    var score: Double
}

/// 意图匹配结果（供 Gate / UI）。
struct SkillMatchResult: Equatable, Sendable {
    var needSkill: Bool
    var picks: [SkillSearchHit]
    var confidence: Double
    var reason: String
    /// 未安装但目录命中，可引导商店安装。
    var catalogOnlyPicks: [SkillSearchHit]

    static let none = SkillMatchResult(
        needSkill: false,
        picks: [],
        confidence: 0,
        reason: "",
        catalogOnlyPicks: []
    )

    var primary: SkillManifest? { picks.first?.manifest }
}

/// 发送前推荐条状态。
struct SkillSuggestion: Equatable, Sendable {
    var result: SkillMatchResult
    var promptSnapshot: String
}

/// LLM 重排 JSON 解码。
struct SkillRerankPayload: Codable, Equatable, Sendable {
    var need_skill: Bool?
    var skill_ids: [String]?
    var confidence: Double?
    var reason: String?
}
