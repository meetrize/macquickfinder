import XCTest
@testable import Explorer

final class SkillIntentMatcherTests: XCTestCase {
    func testIndexRanksTriggerHitsHigher() {
        let organize = SkillManifest(
            id: "meofind-file-organize",
            slug: "meofind-file-organize",
            name: "文件整理助手",
            description: "整理当前目录文件",
            category: "files",
            tags: ["organize"],
            triggers: ["整理", "organize"],
            priority: 10,
            version: "1.0.0",
            source: "builtin",
            installState: .builtin,
            updatedAt: Date(),
            hubSlug: nil
        )
        let summarize = SkillManifest(
            id: "meofind-doc-summarize",
            slug: "meofind-doc-summarize",
            name: "文档摘要",
            description: "长文档摘要",
            category: "documents",
            tags: ["summary"],
            triggers: ["摘要", "summarize"],
            priority: 8,
            version: "1.0.0",
            source: "builtin",
            installState: .builtin,
            updatedAt: Date(),
            hubSlug: nil
        )
        let index = SkillIndex(records: [organize, summarize])
        let hits = index.search(prompt: "请帮我整理这个文件夹", topK: 5)
        XCTAssertFalse(hits.isEmpty)
        XCTAssertEqual(hits.first?.manifest.id, "meofind-file-organize")
    }

    func testHeuristicRerankNeedsSkillOnStrongTrigger() {
        let manifest = BuiltinSkills.manifests().first { $0.id == "meofind-file-organize" }!
        let hits = [SkillSearchHit(manifest: manifest, score: 9)]
        let result = SkillIntentMatcher.heuristicRerank(prompt: "整理桌面文件", hits: hits)
        XCTAssertTrue(result.needSkill)
        XCTAssertGreaterThanOrEqual(result.confidence, 0.75)
        XCTAssertEqual(result.primary?.id, "meofind-file-organize")
    }

    func testHeuristicSkipsTinyChitchat() {
        let manifest = BuiltinSkills.manifests().first { $0.id == "meofind-doc-summarize" }!
        let hits = [SkillSearchHit(manifest: manifest, score: 3)]
        let result = SkillIntentMatcher.heuristicRerank(prompt: "你好", hits: hits)
        XCTAssertFalse(result.needSkill)
    }

    func testWeakCatalogHitDoesNotRecommend() {
        var lawyer = BuiltinSkills.manifests().first { $0.id == "meofind-doc-summarize" }!
        lawyer.id = "lawyer-assistant"
        lawyer.name = "律师助手"
        lawyer.installState = .catalogOnly
        lawyer.triggers = ["合同", "诉讼"]
        lawyer.tags = ["法律"]
        let hits = [SkillSearchHit(manifest: lawyer, score: 4.2)]
        let result = SkillIntentMatcher.heuristicRerank(
            prompt: "帮我分析一下股票 常山北明，明天能不能买？",
            hits: hits
        )
        XCTAssertFalse(result.needSkill)
        XCTAssertTrue(result.catalogOnlyPicks.isEmpty)
        XCTAssertFalse(SkillIntentMatcher.shouldPresentSuggestion(result))
    }

    func testHeuristicKeepsMultipleStrongCatalogSkills() {
        let a = SkillManifest(
            id: "web-a",
            slug: "web-a",
            name: "网站设计工作流",
            description: "公司官网设计流程",
            category: "design-media",
            tags: ["网站设计"],
            triggers: ["网站设计", "官网"],
            priority: 5,
            version: "1.0.0",
            source: "skillhub",
            installState: .catalogOnly,
            updatedAt: Date(),
            hubSlug: "web-a"
        )
        let b = SkillManifest(
            id: "web-b",
            slug: "web-b",
            name: "Ui Ux Pro Max",
            description: "UI UX 网站设计",
            category: "design-media",
            tags: ["网站设计", "UI"],
            triggers: ["网站设计", "UI"],
            priority: 4,
            version: "1.0.0",
            source: "skillhub",
            installState: .catalogOnly,
            updatedAt: Date(),
            hubSlug: "web-b"
        )
        let c = SkillManifest(
            id: "web-c",
            slug: "web-c",
            name: "EvoWeb Website Builder",
            description: "建站工具",
            category: "design-media",
            tags: ["建站"],
            triggers: ["网站", "建站"],
            priority: 3,
            version: "1.0.0",
            source: "skillhub",
            installState: .catalogOnly,
            updatedAt: Date(),
            hubSlug: "web-c"
        )
        let hits = [
            SkillSearchHit(manifest: a, score: 12),
            SkillSearchHit(manifest: b, score: 11),
            SkillSearchHit(manifest: c, score: 10),
        ]
        let result = SkillIntentMatcher.heuristicRerank(prompt: "帮我做一个公司网站设计", hits: hits)
        XCTAssertTrue(result.needSkill)
        XCTAssertGreaterThanOrEqual(result.catalogOnlyPicks.count, 2)
        let choices = SkillIntentMatcher.suggestionChoices(from: result)
        XCTAssertGreaterThanOrEqual(choices.count, 2)
    }

    func testMergeLLMKeepsMultipleSkillIDs() {
        let a = SkillManifest(
            id: "a",
            slug: "a",
            name: "A",
            description: "design",
            category: "design",
            tags: [],
            triggers: [],
            priority: 1,
            version: "1",
            source: "skillhub",
            installState: .catalogOnly,
            updatedAt: Date(),
            hubSlug: "a"
        )
        let b = SkillManifest(
            id: "b",
            slug: "b",
            name: "B",
            description: "design",
            category: "design",
            tags: [],
            triggers: [],
            priority: 1,
            version: "1",
            source: "skillhub",
            installState: .catalogOnly,
            updatedAt: Date(),
            hubSlug: "b"
        )
        let candidates = [
            SkillSearchHit(manifest: a, score: 10),
            SkillSearchHit(manifest: b, score: 9),
        ]
        let merged = SkillIntentMatcher.mergeLLM(
            SkillRerankPayload(need_skill: true, skill_ids: ["a", "b"], confidence: 0.9, reason: "多个建站技能"),
            candidates: candidates,
            fallback: .none
        )
        XCTAssertEqual(merged.catalogOnlyPicks.count, 2)
        XCTAssertTrue(SkillIntentMatcher.shouldPresentSuggestion(merged))
    }

    func testLLMRejectClearsCatalogNoise() {
        var lawyer = BuiltinSkills.manifests().first { $0.id == "meofind-doc-summarize" }!
        lawyer.id = "lawyer-assistant"
        lawyer.name = "律师助手"
        lawyer.installState = .catalogOnly
        let fallback = SkillMatchResult(
            needSkill: false,
            picks: [],
            confidence: 0.4,
            reason: "no fit",
            catalogOnlyPicks: [SkillSearchHit(manifest: lawyer, score: 4)]
        )
        let payload = SkillRerankPayload(
            need_skill: false,
            skill_ids: [],
            confidence: 0.9,
            reason: "候选不覆盖股票分析"
        )
        let merged = SkillIntentMatcher.mergeLLM(
            payload,
            candidates: fallback.catalogOnlyPicks,
            fallback: fallback
        )
        XCTAssertFalse(merged.needSkill)
        XCTAssertTrue(merged.catalogOnlyPicks.isEmpty)
        XCTAssertFalse(SkillIntentMatcher.shouldPresentSuggestion(merged))
    }

    func testParseRerankJSON() {
        let raw = """
        Here you go:
        {"need_skill":true,"skill_ids":["meofind-code-review"],"confidence":0.88,"reason":"code review"}
        """
        let parsed = SkillIntentMatcher.parseRerankJSON(raw)
        XCTAssertEqual(parsed?.need_skill, true)
        XCTAssertEqual(parsed?.skill_ids, ["meofind-code-review"])
        XCTAssertEqual(parsed?.confidence, 0.88)
    }

    func testSkillAttachmentStripsFrontmatter() {
        let md = """
        ---
        name: demo
        description: x
        ---

        # Body
        Hello
        """
        let body = SkillAttachment.stripFrontmatter(md)
        XCTAssertTrue(body.contains("# Body"))
        XCTAssertFalse(body.contains("name: demo"))
    }

    func testBlacklistExcludedFromSearch() {
        let records = BuiltinSkills.manifests()
        let index = SkillIndex(records: records)
        let blocked = Set(["meofind-file-organize"])
        let hits = index.search(prompt: "整理文件 organize", topK: 8, blacklist: blocked)
        XCTAssertFalse(hits.contains { $0.manifest.id == "meofind-file-organize" })
    }

    func testL10nSkillsKeysResolved() {
        XCTAssertNotEqual(L10n.AI.Skills.useAndSend, "ai.skills.use_and_send")
        XCTAssertNotEqual(L10n.AI.Skills.matching, "ai.skills.matching")
        XCTAssertNotEqual(L10n.AI.Skills.viewOnHub, "ai.skills.view_on_hub")
        XCTAssertNotEqual(L10n.AI.Skills.chooseOne, "ai.skills.choose_one")
        XCTAssertNotEqual(L10n.AI.Skills.multipleFound, "ai.skills.multiple_found")
        XCTAssertNotEqual(L10n.AI.Skills.matchIntent, "ai.skills.match_intent")
        XCTAssertNotEqual(L10n.AI.Skills.matchIntentHelp, "ai.skills.match_intent_help")
        XCTAssertNotEqual(L10n.AI.Skills.chipNoDescription, "ai.skills.chip_no_description")
        XCTAssertNotEqual(L10n.Settings.AI.skillsSection, "settings.ai.skills_section")
        XCTAssertNotEqual(L10n.Settings.AI.skillMatchSuggest, "settings.ai.skill_match_suggest")
        XCTAssertNotEqual(L10n.AI.Skills.suggestTitle("X"), "ai.skills.suggest_title %@")
    }

    func testLiveSearchKeywordsForWebsitePrompt() {
        let keys = SkillHubLiveQuery.keywords(from: "帮我做一个专业的公司网页，公司是南京悠然")
        XCTAssertTrue(
            keys.contains("网页设计")
                || keys.contains("网站设计")
                || keys.contains("公司官网")
                || keys.contains("建站")
        )
    }

    func testFrontmatterParsesAutoTriggerKeywords() {
        let md = """
        ---
        name: cn-financial-scraper
        display_name: 全能金融爬虫
        description: |
          A股报告与行情分析
        auto_trigger:
          keywords: [股票分析, 实时行情, 财报解读]
        ---

        # Body
        """
        let parsed = SkillFrontmatter.parse(md)
        XCTAssertEqual(parsed.name, "全能金融爬虫")
        XCTAssertTrue(parsed.description?.contains("A股") == true)
        XCTAssertTrue(parsed.triggers.contains("股票分析"))
        let enriched = SkillFrontmatter.enrich(
            SkillManifest(
                id: "cnfinancialscraper",
                slug: "cnfinancialscraper",
                name: "cnfinancialscraper",
                description: "",
                category: "skillhub",
                tags: [],
                triggers: [],
                priority: 0,
                version: "0.0.0",
                source: "skillhub",
                installState: .installed,
                updatedAt: Date(),
                hubSlug: "cnfinancialscraper"
            ),
            markdown: md
        )
        XCTAssertEqual(enriched.name, "全能金融爬虫")
        XCTAssertFalse(enriched.triggers.isEmpty)
        XCTAssertFalse(enriched.description.isEmpty)
    }

    func testCatalogKeywordCardIncludesTriggersAndTags() {
        let manifest = BuiltinSkills.manifests().first { $0.id == "meofind-file-organize" }!
        let card = SkillIntentMatcher.catalogKeywordCard(
            for: SkillSearchHit(manifest: manifest, score: 7.5)
        )
        XCTAssertTrue(card.contains("id: meofind-file-organize"))
        XCTAssertTrue(card.contains("triggers:"))
        XCTAssertTrue(card.contains("tags:"))
        XCTAssertTrue(card.contains("整理") || card.contains("organize"))
    }

    func testSkillHubRemoteMapsToCatalogManifest() {
        let remote = SkillHubClient.RemoteSkill(
            slug: "demo-skill",
            name: "Demo",
            version: "1.2.3",
            downloads: 12000,
            description: "A demo skill",
            summary: nil,
            category: "tools",
            tags: ["demo"]
        )
        let manifest = remote.asManifest()
        XCTAssertEqual(manifest.id, "demo-skill")
        XCTAssertEqual(manifest.installState, .catalogOnly)
        XCTAssertEqual(manifest.source, "skillhub")
        XCTAssertEqual(manifest.hubSlug, "demo-skill")
        XCTAssertGreaterThan(manifest.priority, 0)
        XCTAssertEqual(manifest.hubPageURL?.absoluteString, "https://skillhub.cn/skills/demo-skill")
    }

    func testHubPageURLRewritesAPIHost() {
        var m = BuiltinSkills.manifests().first { $0.id == "meofind-file-organize" }!
        m.source = "skillhub"
        m.hubSlug = "okflow-frontend"
        m.homepage = "https://api.skillhub.cn/org-x/okflow-frontend"
        XCTAssertEqual(
            m.hubPageURL?.absoluteString,
            "https://skillhub.cn/org-x/okflow-frontend"
        )
        XCTAssertNil(BuiltinSkills.manifests().first { $0.id == "meofind-file-organize" }?.hubPageURL)
    }

    func testSkillHubV1SearchJSONMapsSlugAndDisplayName() throws {
        let json = """
        {
          "slug": "okflow-frontend-interface-designer",
          "name": "网页设计",
          "displayName": "网页设计",
          "downloads": 406,
          "description": "网页与后台界面设计方案",
          "category": "design-media",
          "tags": [],
          "version": "3.1.0",
          "namespace": { "publicSlug": "okflow-frontend-interface-designer" }
        }
        """.data(using: .utf8)!
        let remote = try JSONDecoder().decode(SkillHubClient.RemoteSkill.self, from: json)
        let manifest = remote.asManifest()
        XCTAssertEqual(manifest.id, "okflow-frontend-interface-designer")
        XCTAssertEqual(manifest.name, "网页设计")
        XCTAssertEqual(manifest.category, "design-media")
        XCTAssertEqual(manifest.hubSlug, "okflow-frontend-interface-designer")
    }

    func testSkillHubSearchCacheRoundTrip() async throws {
        SkillHubClient.clearSearchCache()
        SkillHubClient.searchCacheTTL = 60
        // 第一次打网；第二次应命中内存缓存（同关键词同 pageSize）。
        let first = try await SkillHubClient.searchSkills(keyword: "网页设计", pageSize: 3)
        XCTAssertFalse(first.isEmpty, "SkillHub v1/search 应返回网页设计相关技能")
        let second = try await SkillHubClient.searchSkills(keyword: "网页设计", pageSize: 3)
        XCTAssertEqual(first.map(\.resolvedSlug), second.map(\.resolvedSlug))
        SkillHubClient.clearSearchCache()
    }

    func testSuggestionPageSlicesFivePerPage() {
        let hits: [SkillSearchHit] = (0..<12).map { index in
            let id = "skill-\(index)"
            let manifest = SkillManifest(
                id: id,
                slug: id,
                name: "Skill \(index)",
                description: "d",
                category: "general",
                tags: [],
                triggers: [],
                priority: Double(12 - index),
                version: "1",
                source: "skillhub",
                installState: .catalogOnly,
                updatedAt: Date(),
                hubSlug: id
            )
            return SkillSearchHit(manifest: manifest, score: Double(12 - index))
        }
        let page0 = SkillIntentMatcher.suggestionPage(choices: hits, page: 0)
        XCTAssertEqual(page0.pageCount, 3)
        XCTAssertEqual(page0.items.count, 5)
        XCTAssertEqual(page0.items.first?.manifest.id, "skill-0")

        let page1 = SkillIntentMatcher.suggestionPage(choices: hits, page: 1)
        XCTAssertEqual(page1.page, 1)
        XCTAssertEqual(page1.items.count, 5)
        XCTAssertEqual(page1.items.first?.manifest.id, "skill-5")

        let page2 = SkillIntentMatcher.suggestionPage(choices: hits, page: 2)
        XCTAssertEqual(page2.items.count, 2)
        XCTAssertEqual(page2.items.last?.manifest.id, "skill-11")

        let clamped = SkillIntentMatcher.suggestionPage(choices: hits, page: 99)
        XCTAssertEqual(clamped.page, 2)
    }
}
