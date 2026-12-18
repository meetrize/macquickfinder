import Foundation

/// Stage1 本地召回候选池 → Stage2 **AI 判定轮**（目录关键词 + 用户意图）→ Gate。
enum SkillIntentMatcher {
    static let defaultTopK = 16
    static let maxInstalledInPool = 40
    static let maxCatalogInPool = 24
    /// 推荐条写入结果的最大候选数（UI 分页浏览；每页见 `suggestionPageSize`）。
    static let maxSuggestionPool = 24
    /// 推荐列表每页条数。
    static let suggestionPageSize = 5
    /// 模型一次最多回几个 id（其余由检索池 enrich 补齐）。
    static let maxLLMSkillIDs = 12
    static let matchTimeoutNanoseconds: UInt64 = 1_200_000_000
    /// 已安装技能启发式兜底最低分。
    static let minInstalledScore: Double = 5.5
    /// 未安装目录技能启发式兜底更严。
    static let minCatalogScore: Double = 8.0

    // MARK: - Candidate pool

    /// 组装交给 AI 的候选：全部已安装/内置（含关键词）+ 检索到的目录项。
    @MainActor
    static func buildCandidatePool(
        prompt: String,
        store: SkillStore,
        chatMode: AIChatMode?
    ) -> [SkillSearchHit] {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var byID: [String: SkillSearchHit] = [:]

        // 1) 已安装 / 内置：整表进池（通常量小），按检索分排序；无分则 priority。
        let installedRanked = store.index.search(
            prompt: trimmed.isEmpty ? " " : trimmed,
            topK: max(maxInstalledInPool, defaultTopK),
            blacklist: store.blacklistIDs,
            includeCatalogOnly: false,
            chatMode: chatMode
        )
        for hit in installedRanked {
            byID[hit.manifest.id] = hit
        }
        for manifest in store.installed where !store.blacklistIDs.contains(manifest.id) {
            if byID[manifest.id] == nil {
                byID[manifest.id] = SkillSearchHit(manifest: manifest, score: manifest.priority)
            }
        }

        // 2) 目录未安装：仅检索 top，避免把整库塞进 prompt。
        let catalogHits = store.index.search(
            prompt: trimmed,
            topK: maxCatalogInPool,
            blacklist: store.blacklistIDs,
            includeCatalogOnly: true,
            chatMode: chatMode
        ).filter { $0.manifest.installState == .catalogOnly }
        for hit in catalogHits {
            byID[hit.manifest.id] = hit
        }

        return Array(byID.values)
            .sorted {
                if abs($0.score - $1.score) > 0.001 { return $0.score > $1.score }
                let aInstalled = $0.manifest.installState != .catalogOnly
                let bInstalled = $1.manifest.installState != .catalogOnly
                if aInstalled != bInstalled { return aInstalled && !bInstalled }
                return $0.manifest.priority > $1.manifest.priority
            }
            .prefix(maxInstalledInPool + maxCatalogInPool)
            .map { $0 }
    }

    /// 把候选格式化成「目录关键词卡」，供 AI 阅读。
    static func catalogKeywordCard(for hit: SkillSearchHit) -> String {
        let m = hit.manifest
        let state: String
        switch m.installState {
        case .builtin: state = "builtin"
        case .installed: state = "installed"
        case .catalogOnly: state = "catalog_not_installed"
        }
        let tags = m.tags.isEmpty ? "-" : m.tags.joined(separator: ",")
        let triggers = m.triggers.isEmpty ? "-" : m.triggers.joined(separator: ",")
        let desc = m.description.replacingOccurrences(of: "\n", with: " ")
        return """
        - id: \(m.id)
          name: \(m.name)
          state: \(state)
          category: \(m.category)
          tags: \(tags)
          triggers: \(triggers)
          description: \(desc)
          retrieve_score: \(String(format: "%.2f", hit.score))
        """
    }

    // MARK: - Local heuristic (AI 超时兜底)

    @MainActor
    static func matchLocally(
        prompt: String,
        store: SkillStore,
        chatMode: AIChatMode?,
        skipIfSlashExpanded: Bool
    ) -> SkillMatchResult {
        if store.matchMode == .off { return .none }
        if !store.intentMatchEnabled { return .none }
        if skipIfSlashExpanded { return .none }

        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }

        let pool = buildCandidatePool(prompt: trimmed, store: store, chatMode: chatMode)
        let installedHits = pool.filter { $0.manifest.installState != .catalogOnly }
        let catalogHits = pool.filter { $0.manifest.installState == .catalogOnly }
        return heuristicRerank(
            prompt: trimmed,
            installedHits: installedHits,
            catalogHits: catalogHits
        )
    }

    static func heuristicRerank(
        prompt: String,
        installedHits: [SkillSearchHit],
        catalogHits: [SkillSearchHit]
    ) -> SkillMatchResult {
        let lower = prompt.lowercased()

        if let best = installedHits.first {
            let triggerHit = best.manifest.triggers.contains { lower.contains($0.lowercased()) }
            var confidence = min(0.95, max(0.2, best.score / 12.0))
            if triggerHit { confidence = max(confidence, 0.82) }

            let strong = triggerHit || best.score >= minInstalledScore
            if strong, confidence >= 0.55 {
                return SkillMatchResult(
                    needSkill: true,
                    picks: [best],
                    confidence: confidence,
                    reason: triggerHit
                        ? L10n.AI.Skills.reasonTrigger(best.manifest.name)
                        : L10n.AI.Skills.reasonRelated(best.manifest.name),
                    catalogOnlyPicks: []
                )
            }
        }

        let strongCatalogs = catalogHits.filter { hit in
            let triggerHit = hit.manifest.triggers.contains { lower.contains($0.lowercased()) }
            return triggerHit || hit.score >= minCatalogScore
        }
        if let bestCatalog = strongCatalogs.first {
            let triggerHit = bestCatalog.manifest.triggers.contains { lower.contains($0.lowercased()) }
            let confidence = min(0.9, max(0.6, bestCatalog.score / 12.0))
            let floor = bestCatalog.score * 0.55
            let choices = Array(
                strongCatalogs
                    .filter { $0.score >= floor || $0.manifest.id == bestCatalog.manifest.id }
                    .prefix(maxSuggestionPool)
            )
            return SkillMatchResult(
                needSkill: true,
                picks: [],
                confidence: confidence,
                reason: choices.count > 1
                    ? L10n.AI.Skills.multipleFound
                    : (triggerHit
                        ? L10n.AI.Skills.reasonTrigger(bestCatalog.manifest.name)
                        : L10n.AI.Skills.reasonRelated(bestCatalog.manifest.name)),
                catalogOnlyPicks: choices
            )
        }

        return .none
    }

    static func heuristicRerank(prompt: String, hits: [SkillSearchHit]) -> SkillMatchResult {
        let installed = hits.filter { $0.manifest.installState != .catalogOnly }
        let catalog = hits.filter { $0.manifest.installState == .catalogOnly }
        return heuristicRerank(prompt: prompt, installedHits: installed, catalogHits: catalog)
    }

    // MARK: - AI judgment round

    /// 专用推荐轮：把用户意图 + 技能目录关键词卡交给模型判定。
    static func judgeWithAI(
        prompt: String,
        candidates: [SkillSearchHit],
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        fallback: SkillMatchResult = .none
    ) async -> SkillMatchResult {
        let top = Array(candidates.prefix(maxInstalledInPool + maxCatalogInPool))
        guard !top.isEmpty else { return .none }

        let catalogBlock = top.map(catalogKeywordCard(for:)).joined(separator: "\n")
        let system = """
        You are MeoFind's skill matcher. You receive the user intent and a skill catalog
        (each skill has id, name, category, tags, triggers/keywords, description).

        Decide whether any skill should be attached to help answer the user.
        Reply with ONLY JSON:
        {"need_skill":true|false,"skill_ids":["id"],"confidence":0.0-1.0,"reason":"short Chinese or English"}

        Rules:
        1. Match by user intent against tags/triggers/description — not by loose word overlap alone.
        2. If several skills clearly help (e.g. multiple website/design skills), return up to \(maxLLMSkillIDs) skill_ids ordered best-first so the user can choose. Do NOT force a single vendor.
        3. If only one fits well, skill_ids may have length 1. If none fit, need_skill=false and skill_ids=[].
        4. Never pick an unrelated "closest" skill (e.g. lawyer for stock trading).
        5. Prefer state=installed/builtin over catalog_not_installed when equally fit; still list other strong catalog options after.
        6. reason should briefly explain the match or why none fit (Chinese OK).
        """
        let user = """
        ## User intent
        \(prompt)

        ## Skill catalog (keywords)
        \(catalogBlock)
        """

        do {
            let text = try await AIChatService.completeOnce(
                provider: provider,
                model: model,
                apiKey: apiKey,
                messages: [
                    AIChatRequestMessage(role: .system, content: system),
                    AIChatRequestMessage(role: .user, content: user),
                ],
                timeoutSeconds: 12
            )
            if let parsed = parseRerankJSON(text) {
                return mergeLLM(parsed, candidates: top, fallback: fallback)
            }
        } catch {
            return fallback
        }
        return fallback
    }

    /// 兼容旧名。
    static func refineWithLLMIfPossible(
        prompt: String,
        local: SkillMatchResult,
        candidates: [SkillSearchHit],
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?
    ) async -> SkillMatchResult {
        await judgeWithAI(
            prompt: prompt,
            candidates: candidates,
            provider: provider,
            model: model,
            apiKey: apiKey,
            fallback: local
        )
    }

    static func parseRerankJSON(_ raw: String) -> SkillRerankPayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let jsonSlice: String
        if let start = trimmed.firstIndex(of: "{"),
           let end = trimmed.lastIndex(of: "}") {
            jsonSlice = String(trimmed[start...end])
        } else {
            jsonSlice = trimmed
        }
        guard let data = jsonSlice.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SkillRerankPayload.self, from: data)
    }

    static func mergeLLM(
        _ payload: SkillRerankPayload,
        candidates: [SkillSearchHit],
        fallback: SkillMatchResult
    ) -> SkillMatchResult {
        let need = payload.need_skill ?? false
        let confidence = min(1, max(0, payload.confidence ?? fallback.confidence))
        let reason = (payload.reason?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? fallback.reason

        guard need else {
            return SkillMatchResult(
                needSkill: false,
                picks: [],
                confidence: confidence,
                reason: reason,
                catalogOnlyPicks: []
            )
        }

        let ids = payload.skill_ids ?? []
        var picked = ids.compactMap { id in candidates.first { $0.manifest.id == id } }
        // 模型只回 1 个时，用同批高分目录候选补齐，方便用户选择（如多个「网站设计」）。
        picked = enrichChoices(seed: picked, from: candidates)

        guard !picked.isEmpty else {
            return SkillMatchResult(
                needSkill: false,
                picks: [],
                confidence: confidence,
                reason: reason,
                catalogOnlyPicks: []
            )
        }

        let installed = picked.filter { $0.manifest.installState != .catalogOnly }
        let catalog = picked.filter { $0.manifest.installState == .catalogOnly }
        let displayReason = (installed.count + catalog.count) > 1
            ? (reason.isEmpty ? L10n.AI.Skills.multipleFound : reason)
            : reason
        return SkillMatchResult(
            needSkill: true,
            picks: Array(installed.prefix(maxSuggestionPool)),
            confidence: confidence,
            reason: displayReason,
            catalogOnlyPicks: Array(catalog.prefix(maxSuggestionPool))
        )
    }

    /// 在已有命中基础上，补同池高分候选（最多 `maxSuggestionPool`）。
    static func enrichChoices(
        seed: [SkillSearchHit],
        from candidates: [SkillSearchHit]
    ) -> [SkillSearchHit] {
        var result = seed
        var seen = Set(seed.map(\.manifest.id))
        let floor: Double = {
            if let best = seed.map(\.score).max() { return best * 0.5 }
            return minCatalogScore * 0.75
        }()
        let seedAllCatalog = !seed.isEmpty && seed.allSatisfy { $0.manifest.installState == .catalogOnly }
        for hit in candidates {
            if result.count >= maxSuggestionPool { break }
            if seen.contains(hit.manifest.id) { continue }
            if hit.score < floor, !seed.isEmpty { continue }
            // 种子全是目录未装时，优先补其他目录项，避免冲进无关已安装技能。
            if seedAllCatalog, hit.manifest.installState != .catalogOnly { continue }
            result.append(hit)
            seen.insert(hit.manifest.id)
        }
        return Array(result.prefix(maxSuggestionPool))
    }

    static func shouldPresentSuggestion(_ result: SkillMatchResult) -> Bool {
        guard result.needSkill else { return false }
        return result.primary != nil || result.catalogOnlyPicks.first != nil
    }

    /// 推荐条可选列表：已安装优先，再目录未装（完整池；UI 再按页切片）。
    static func suggestionChoices(from result: SkillMatchResult) -> [SkillSearchHit] {
        var list = result.picks
        for hit in result.catalogOnlyPicks where !list.contains(where: { $0.manifest.id == hit.manifest.id }) {
            list.append(hit)
        }
        return Array(list.prefix(maxSuggestionPool))
    }

    /// 当前页切片；`page` 从 0 起，越界时夹到合法页。
    static func suggestionPage(
        choices: [SkillSearchHit],
        page: Int,
        pageSize: Int = suggestionPageSize
    ) -> (items: [SkillSearchHit], page: Int, pageCount: Int) {
        let size = max(1, pageSize)
        let pageCount = max(1, Int(ceil(Double(choices.count) / Double(size))))
        let clamped = min(max(0, page), pageCount - 1)
        let start = clamped * size
        let end = min(start + size, choices.count)
        let items = start < end ? Array(choices[start..<end]) : []
        return (items, clamped, pageCount)
    }
}
