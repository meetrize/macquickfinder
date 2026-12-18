import Foundation

/// 从用户意图提取 SkillHub 在线检索关键词（非 MainActor，便于单测）。
enum SkillHubLiveQuery {
    static func keywords(from prompt: String) -> [String] {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var keys: [String] = []
        let pairs: [(String, String)] = [
            ("网页", "网页设计"), ("官网", "公司官网"), ("网站", "网站设计"), ("建站", "建站"),
            ("公司页", "公司官网"), ("企业站", "企业官网"),
            ("landing", "landing page"), ("website", "website"), ("frontend", "frontend design"),
            ("股票", "股票分析"), ("行情", "实时行情"), ("PPT", "PPT"), ("公文", "公文"),
            ("浏览器", "browser"), ("爬虫", "爬虫"),
        ]
        let lower = trimmed.lowercased()
        for (needle, keyword) in pairs where lower.contains(needle.lowercased()) {
            if !keys.contains(keyword) { keys.append(keyword) }
        }
        if keys.isEmpty {
            keys.append(String(trimmed.prefix(24)))
        }
        return keys
    }
}

/// SkillHub 公开 HTTP API（商店同步/安装；匹配时按意图在线检索，结果短缓存）。
enum SkillHubClient {
    static var baseURL = URL(string: "https://api.skillhub.cn")!

    /// 检索结果内存短缓存 TTL（秒）；避免同一意图连发重复打网。
    static var searchCacheTTL: TimeInterval = 15 * 60

    private static let cacheLock = NSLock()
    private static var searchCache: [String: (fetchedAt: Date, skills: [RemoteSkill])] = [:]

    struct RemoteSkill: Decodable, Sendable, Equatable {
        var slug: String?
        var name: String?
        var displayName: String?
        var version: String?
        var downloads: Int?
        var description: String?
        var summary: String?
        var category: String?
        var tags: [String]?
        var homepage: String?
        var namespace: Namespace?

        struct Namespace: Decodable, Sendable, Equatable {
            var publicSlug: String?
            var canonicalName: String?
            var handle: String?
        }

        enum CodingKeys: String, CodingKey {
            case slug, name, displayName, version, downloads, description, summary, category, tags, homepage, namespace
            case descriptionZh = "description_zh"
        }

        init(
            slug: String? = nil,
            name: String? = nil,
            displayName: String? = nil,
            version: String? = nil,
            downloads: Int? = nil,
            description: String? = nil,
            summary: String? = nil,
            category: String? = nil,
            tags: [String]? = nil,
            homepage: String? = nil,
            namespace: Namespace? = nil
        ) {
            self.slug = slug
            self.name = name
            self.displayName = displayName
            self.version = version
            self.downloads = downloads
            self.description = description
            self.summary = summary
            self.category = category
            self.tags = tags
            self.homepage = homepage
            self.namespace = namespace
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            slug = try c.decodeIfPresent(String.self, forKey: .slug)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
            version = try c.decodeIfPresent(String.self, forKey: .version)
            downloads = try c.decodeIfPresent(Int.self, forKey: .downloads)
            description = try c.decodeIfPresent(String.self, forKey: .description)
                ?? c.decodeIfPresent(String.self, forKey: .descriptionZh)
            summary = try c.decodeIfPresent(String.self, forKey: .summary)
            category = try c.decodeIfPresent(String.self, forKey: .category)
            tags = try c.decodeIfPresent([String].self, forKey: .tags)
            homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
            namespace = try c.decodeIfPresent(Namespace.self, forKey: .namespace)
        }

        var resolvedSlug: String? {
            let primary = slug?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let primary, !primary.isEmpty { return primary }
            let nested = namespace?.publicSlug?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let nested, !nested.isEmpty { return nested }
            return nil
        }

        func asManifest(now: Date = Date()) -> SkillManifest {
            let id = resolvedSlug ?? UUID().uuidString
            let title = (displayName?.trimmingCharacters(in: .whitespacesAndNewlines))
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? (name?.trimmingCharacters(in: .whitespacesAndNewlines))
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? id
            let desc = description ?? summary ?? ""
            let home: String? = {
                if let homepage, !homepage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return homepage
                }
                if let handle = namespace?.handle?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !handle.isEmpty {
                    return "https://skillhub.cn/skills/\(handle)/\(id)"
                }
                return "https://skillhub.cn/skills/\(id)"
            }()
            return SkillManifest(
                id: id,
                slug: id,
                name: title,
                description: desc,
                category: category ?? "skillhub",
                tags: tags ?? [],
                triggers: tags ?? [],
                priority: Double(min(downloads ?? 0, 50_000)) / 10_000.0,
                version: version ?? "0.0.0",
                source: "skillhub",
                installState: .catalogOnly,
                updatedAt: now,
                hubSlug: id,
                homepage: home
            )
        }
    }

    private struct ListEnvelope: Decodable {
        var code: Int?
        var message: String?
        var data: ListData?
    }

    private struct ListData: Decodable {
        var total: Int?
        var skills: [RemoteSkill]?
    }

    private struct SearchEnvelope: Decodable {
        var results: [RemoteSkill]?
    }

    private struct DetailEnvelope: Decodable {
        var code: Int?
        var message: String?
        var data: RemoteSkill?
    }

    /// 意图/关键词检索：优先 `/api/v1/search`，失败回退 `/api/skills?keyword=`；命中内存短缓存则不打网。
    static func searchSkills(keyword: String, pageSize: Int = 20) async throws -> [RemoteSkill] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let cacheKey = "\(trimmed.lowercased())|\(pageSize)"
        if let cached = cachedSearch(for: cacheKey) {
            return cached
        }

        var results: [RemoteSkill] = []
        do {
            results = try await searchSkillsV1(query: trimmed, limit: pageSize)
        } catch {
            results = []
        }
        if results.isEmpty {
            results = try await searchSkillsList(keyword: trimmed, pageSize: pageSize)
        }
        storeSearchCache(cacheKey, results)
        return results
    }

    /// 测试/调试：清空检索短缓存。
    static func clearSearchCache() {
        cacheLock.lock()
        searchCache.removeAll()
        cacheLock.unlock()
    }

    private static func searchSkillsV1(query: String, limit: Int) async throws -> [RemoteSkill] {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/v1/search"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(max(1, min(limit, 50)))),
        ]
        guard let url = components.url else { throw SkillStoreError.hub("Invalid SkillHub search URL") }
        let (data, response) = try await URLSession.shared.data(from: url)
        try validateHTTP(response)
        let env = try JSONDecoder().decode(SearchEnvelope.self, from: data)
        return env.results ?? []
    }

    private static func searchSkillsList(keyword: String, pageSize: Int) async throws -> [RemoteSkill] {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/skills"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "sortBy", value: "downloads"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "pageSize", value: String(pageSize)),
        ]
        guard let url = components.url else { throw SkillStoreError.hub("Invalid SkillHub URL") }
        let (data, response) = try await URLSession.shared.data(from: url)
        try validateHTTP(response)
        let env = try JSONDecoder().decode(ListEnvelope.self, from: data)
        if let code = env.code, code != 0 {
            throw SkillStoreError.hub(env.message ?? "SkillHub error \(code)")
        }
        return env.data?.skills ?? []
    }

    private static func cachedSearch(for key: String) -> [RemoteSkill]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let entry = searchCache[key] else { return nil }
        guard Date().timeIntervalSince(entry.fetchedAt) < searchCacheTTL else {
            searchCache.removeValue(forKey: key)
            return nil
        }
        return entry.skills
    }

    private static func storeSearchCache(_ key: String, _ skills: [RemoteSkill]) {
        cacheLock.lock()
        searchCache[key] = (Date(), skills)
        // 简单上限，避免无界增长
        if searchCache.count > 64 {
            let oldest = searchCache.min { $0.value.fetchedAt < $1.value.fetchedAt }?.key
            if let oldest { searchCache.removeValue(forKey: oldest) }
        }
        cacheLock.unlock()
    }

    static func fetchSkillDetail(slug: String) async throws -> RemoteSkill {
        let url = baseURL
            .appendingPathComponent("api/v1/skills")
            .appendingPathComponent(slug)
        let (data, response) = try await URLSession.shared.data(from: url)
        try validateHTTP(response)
        // 兼容 data 包裹或直接对象
        if let env = try? JSONDecoder().decode(DetailEnvelope.self, from: data),
           let skill = env.data {
            return skill
        }
        if let skill = try? JSONDecoder().decode(RemoteSkill.self, from: data),
           skill.resolvedSlug != nil || skill.name != nil {
            return skill
        }
        // 列表字段不足时仍可用 slug 构造
        return RemoteSkill(slug: slug, name: slug)
    }

    static func downloadSkillZip(slug: String) async throws -> URL {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/v1/download"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "slug", value: slug)]
        guard let url = components.url else { throw SkillStoreError.hub("Invalid download URL") }
        let (tempURL, response) = try await URLSession.shared.download(from: url)
        try validateHTTP(response)
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("skillhub-\(slug)-\(UUID().uuidString).zip")
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }

    struct ExtractedSkill {
        var markdown: String
    }

    /// 用 `/usr/bin/unzip` 解压并定位 SKILL.md（避免引入第三方 zip 库）。
    static func extractSkillMarkdown(fromZipAt zipURL: URL) throws -> ExtractedSkill {
        let outDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skillhub-extract-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outDir) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-qq", zipURL.path, "-d", outDir.path]
        let err = Pipe()
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw SkillStoreError.hub("unzip failed: \(msg)")
        }

        guard let mdURL = findSkillMarkdown(in: outDir) else {
            throw SkillStoreError.missingSkillBody
        }
        let text = try String(contentsOf: mdURL, encoding: .utf8)
        return ExtractedSkill(markdown: text)
    }

    private static func findSkillMarkdown(in directory: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: nil) else {
            return nil
        }
        for case let file as URL in enumerator {
            if file.lastPathComponent.lowercased() == "skill.md" {
                return file
            }
        }
        return nil
    }

    private static func validateHTTP(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw SkillStoreError.hub("Invalid response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SkillStoreError.hub("HTTP \(http.statusCode)")
        }
    }
}
