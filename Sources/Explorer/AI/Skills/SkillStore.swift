import Combine
import Foundation

/// 本机 Skills：安装目录、目录索引、匹配偏好。
@MainActor
final class SkillStore: ObservableObject {
    static let shared = SkillStore()

    @Published private(set) var installed: [SkillManifest] = []
    @Published private(set) var catalog: [SkillManifest] = []
    @Published var matchMode: SkillMatchMode {
        didSet {
            UserDefaults.standard.set(matchMode.rawValue, forKey: AppPreferences.AI.skillMatchMode)
        }
    }
    @Published var autoConfidence: Double {
        didSet {
            UserDefaults.standard.set(autoConfidence, forKey: AppPreferences.AI.skillAutoConfidence)
        }
    }
    @Published var blacklistIDs: Set<String> {
        didSet {
            let arr = Array(blacklistIDs).sorted()
            UserDefaults.standard.set(arr, forKey: AppPreferences.AI.skillBlacklist)
        }
    }
    /// 对话框「匹配技能」开关：关闭时按普通对话发送，不跑意图匹配。
    @Published var intentMatchEnabled: Bool {
        didSet {
            UserDefaults.standard.set(intentMatchEnabled, forKey: AppPreferences.AI.skillIntentMatchEnabled)
        }
    }

    private(set) var index = SkillIndex()
    private let fileManager: FileManager
    private let rootURL: URL
    private let catalogURL: URL

    init(
        fileManager: FileManager = .default,
        rootURL: URL? = nil
    ) {
        self.fileManager = fileManager
        let root = rootURL ?? AISupportPaths.skillsDirectory
        self.rootURL = root
        self.catalogURL = AISupportPaths.skillCatalogURL

        if let raw = UserDefaults.standard.string(forKey: AppPreferences.AI.skillMatchMode),
           let mode = SkillMatchMode(rawValue: raw) {
            self.matchMode = mode
        } else {
            self.matchMode = .suggest
        }
        if UserDefaults.standard.object(forKey: AppPreferences.AI.skillAutoConfidence) != nil {
            self.autoConfidence = UserDefaults.standard.double(forKey: AppPreferences.AI.skillAutoConfidence)
        } else {
            self.autoConfidence = 0.75
        }
        if UserDefaults.standard.object(forKey: AppPreferences.AI.skillIntentMatchEnabled) != nil {
            self.intentMatchEnabled = UserDefaults.standard.bool(forKey: AppPreferences.AI.skillIntentMatchEnabled)
        } else {
            self.intentMatchEnabled = false
        }
        let list = UserDefaults.standard.stringArray(forKey: AppPreferences.AI.skillBlacklist) ?? []
        self.blacklistIDs = Set(list)

        ensureDirectories()
        seedBuiltinsIfNeeded()
        reloadFromDisk()
        enrichInstalledFromSkillMarkdownIfNeeded()
    }

    var matchableRecords: [SkillManifest] {
        var map: [String: SkillManifest] = [:]
        for item in catalog {
            map[item.id] = item
        }
        for item in installed {
            map[item.id] = item
        }
        return Array(map.values)
    }

    func reloadFromDisk() {
        installed = loadInstalledManifests()
        catalog = loadCatalogFile()
        rebuildIndex()
    }

    func rebuildIndex() {
        index = SkillIndex(records: matchableRecords)
        objectWillChange.send()
    }

    // MARK: - Paths

    func directoryURL(forSkillID id: String) -> URL {
        rootURL.appendingPathComponent(sanitizeID(id), isDirectory: true)
    }

    func skillMarkdownURL(forSkillID id: String) -> URL {
        directoryURL(forSkillID: id).appendingPathComponent("SKILL.md")
    }

    func readSkillBody(id: String) -> String? {
        let url = skillMarkdownURL(forSkillID: id)
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }

    // MARK: - Install / Uninstall

    @discardableResult
    func install(
        manifest: SkillManifest,
        skillMarkdown: String,
        overwrite: Bool = true
    ) throws -> SkillManifest {
        let id = sanitizeID(manifest.id)
        let dir = directoryURL(forSkillID: id)
        if fileManager.fileExists(atPath: dir.path) {
            if overwrite {
                try fileManager.removeItem(at: dir)
            } else {
                throw SkillStoreError.alreadyInstalled(id)
            }
        }
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

        var stored = SkillFrontmatter.enrich(manifest, markdown: skillMarkdown)
        stored.id = id
        stored.slug = stored.slug.isEmpty ? id : stored.slug
        if stored.installState == .catalogOnly {
            stored.installState = .installed
        }
        // 目录里若有同 slug 的富描述，优先补空字段
        if let catalogHit = catalog.first(where: { $0.id == id || $0.slug == id || $0.hubSlug == id }) {
            if stored.description.isEmpty { stored.description = catalogHit.description }
            if stored.tags.isEmpty { stored.tags = catalogHit.tags }
            if stored.triggers.isEmpty { stored.triggers = catalogHit.triggers }
            if stored.name == id || stored.name == stored.slug, !catalogHit.name.isEmpty {
                stored.name = catalogHit.name
            }
            if stored.category == "skillhub" || stored.category.isEmpty {
                stored.category = catalogHit.category
            }
        }
        stored.updatedAt = Date()

        let mdURL = dir.appendingPathComponent("SKILL.md")
        try skillMarkdown.data(using: .utf8)?.write(to: mdURL, options: .atomic)

        try writeManifest(stored, in: dir)
        reloadFromDisk()
        return stored
    }

    func uninstall(id: String) throws {
        let dir = directoryURL(forSkillID: id)
        guard fileManager.fileExists(atPath: dir.path) else { return }
        try fileManager.removeItem(at: dir)
        reloadFromDisk()
    }

    func setBlacklisted(_ id: String, blacklisted: Bool) {
        if blacklisted {
            blacklistIDs.insert(id)
        } else {
            blacklistIDs.remove(id)
        }
    }

    // MARK: - Catalog

    func upsertCatalog(_ items: [SkillManifest]) {
        var map: [String: SkillManifest] = [:]
        for item in catalog { map[item.id] = item }
        for item in items {
            var copy = item
            if installed.contains(where: { $0.id == copy.id }) {
                continue
            }
            copy.installState = .catalogOnly
            map[copy.id] = copy
        }
        catalog = Array(map.values).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        persistCatalog()
        rebuildIndex()
    }

    // MARK: - SkillHub

    /// 按用户意图在线搜 SkillHub（`/api/v1/search` 优先），写入本机目录短缓存后返回命中（供本轮 AI 判定）。
    /// 不做热门批量同步；目录 + 内存检索缓存共同充当短缓存。
    func liveSearchAndUpsertCatalog(forPrompt prompt: String, pageSize: Int = 16) async -> [SkillManifest] {
        let keywords = SkillHubLiveQuery.keywords(from: prompt)
        guard !keywords.isEmpty else { return [] }
        var collected: [SkillManifest] = []
        var seen = Set(matchableRecords.map(\.id))
        for keyword in keywords.prefix(3) {
            do {
                let remote = try await SkillHubClient.searchSkills(keyword: keyword, pageSize: pageSize)
                for item in remote.map({ $0.asManifest() }) where !seen.contains(item.id) {
                    seen.insert(item.id)
                    collected.append(item)
                }
            } catch {
                continue
            }
        }
        if !collected.isEmpty {
            upsertCatalog(collected)
        }
        return collected
    }

    func searchSkillHub(keyword: String, pageSize: Int = 20) async throws -> [SkillManifest] {
        let remote = try await SkillHubClient.searchSkills(keyword: keyword, pageSize: pageSize)
        let manifests = remote.map { $0.asManifest() }
        if !manifests.isEmpty {
            upsertCatalog(manifests)
        }
        return manifests
    }

    func installFromSkillHub(slug: String) async throws -> SkillManifest {
        let detail = try await SkillHubClient.fetchSkillDetail(slug: slug)
        let zipURL = try await SkillHubClient.downloadSkillZip(slug: slug)
        defer { try? fileManager.removeItem(at: zipURL) }
        let extracted = try SkillHubClient.extractSkillMarkdown(fromZipAt: zipURL)
        var manifest = detail.asManifest()
        manifest.installState = .installed
        manifest.source = "skillhub"
        return try install(manifest: manifest, skillMarkdown: extracted.markdown)
    }

    // MARK: - Private

    private func ensureDirectories() {
        AISupportPaths.ensureSupportDirectory()
        let aiDir = catalogURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: aiDir.path) {
            try? fileManager.createDirectory(at: aiDir, withIntermediateDirectories: true)
        }
        if !fileManager.fileExists(atPath: rootURL.path) {
            try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        }
    }

    private func seedBuiltinsIfNeeded() {
        let marker = rootURL.appendingPathComponent(".builtins-seeded")
        if fileManager.fileExists(atPath: marker.path) { return }
        for seed in BuiltinSkills.all {
            let dir = directoryURL(forSkillID: seed.id)
            if fileManager.fileExists(atPath: dir.path) { continue }
            let manifest = BuiltinSkills.manifests().first { $0.id == seed.id }!
            _ = try? install(manifest: manifest, skillMarkdown: seed.body, overwrite: false)
        }
        fileManager.createFile(atPath: marker.path, contents: Data("1".utf8))
    }

    private func loadInstalledManifests() -> [SkillManifest] {
        guard let children = try? fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var result: [SkillManifest] = []
        for dir in children {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let manifestURL = dir.appendingPathComponent("manifest.json")
            if let data = try? Data(contentsOf: manifestURL),
               var decoded = try? decoder.decode(SkillManifest.self, from: data) {
                if decoded.installState == .catalogOnly {
                    decoded.installState = .installed
                }
                result.append(decoded)
                continue
            }
            // 无 manifest 时从 SKILL.md 兜底
            let mdURL = dir.appendingPathComponent("SKILL.md")
            guard let mdData = try? Data(contentsOf: mdURL),
                  let md = String(data: mdData, encoding: .utf8) else { continue }
            let fm = SkillAttachment.parseFrontmatter(md)
            let id = dir.lastPathComponent
            result.append(
                SkillManifest(
                    id: id,
                    slug: id,
                    name: fm["name"] ?? id,
                    description: fm["description"] ?? "",
                    category: fm["category"] ?? "general",
                    tags: [],
                    triggers: [],
                    priority: 1,
                    version: fm["version"] ?? "0.0.0",
                    source: "local",
                    installState: .installed,
                    updatedAt: Date(),
                    hubSlug: nil
                )
            )
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func loadCatalogFile() -> [SkillManifest] {
        guard let data = try? Data(contentsOf: catalogURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SkillManifest].self, from: data)) ?? []
    }

    private func persistCatalog() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(catalog) else { return }
        try? data.write(to: catalogURL, options: .atomic)
    }

    /// 已安装但 manifest 空描述/空触发词/缺 SkillHub 链接时，从 SKILL.md（及 catalog）回填。
    private func enrichInstalledFromSkillMarkdownIfNeeded() {
        var changed = false
        for skill in installed {
            let catalogHit = catalog.first(where: {
                $0.id == skill.id || $0.slug == skill.id || $0.hubSlug == skill.hubSlug
                    || ($0.hubSlug != nil && $0.hubSlug == skill.slug)
            })
            let needsBodyEnrich =
                skill.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || skill.triggers.isEmpty
                || skill.tags.isEmpty
                || skill.name == skill.id
            let needsHubLink =
                skill.hubPageURL == nil
                && skill.installState != .builtin
                && catalogHit?.hubPageURL != nil
            guard needsBodyEnrich || needsHubLink else { continue }

            var enriched = skill
            if needsBodyEnrich, let body = readSkillBody(id: skill.id) {
                enriched = SkillFrontmatter.enrich(skill, markdown: body)
            }
            if let catalogHit {
                if enriched.description.isEmpty { enriched.description = catalogHit.description }
                if enriched.tags.isEmpty { enriched.tags = catalogHit.tags }
                if enriched.triggers.isEmpty {
                    enriched.triggers = catalogHit.triggers.isEmpty
                        ? catalogHit.tags
                        : catalogHit.triggers
                }
                if enriched.name == enriched.id, !catalogHit.name.isEmpty {
                    enriched.name = catalogHit.name
                }
                if enriched.homepage == nil || enriched.homepage?.isEmpty == true {
                    enriched.homepage = catalogHit.homepage
                }
                if enriched.hubSlug == nil || enriched.hubSlug?.isEmpty == true {
                    enriched.hubSlug = catalogHit.hubSlug ?? catalogHit.slug
                }
                if !enriched.source.localizedCaseInsensitiveContains("skillhub"),
                   catalogHit.source.localizedCaseInsensitiveContains("skillhub") {
                    enriched.source = catalogHit.source
                }
            }
            guard enriched != skill else { continue }
            enriched.updatedAt = Date()
            try? writeManifest(enriched, in: directoryURL(forSkillID: skill.id))
            changed = true
        }
        if changed {
            reloadFromDisk()
        }
    }

    private func writeManifest(_ manifest: SkillManifest, in dir: URL) throws {
        let manifestURL = dir.appendingPathComponent("manifest.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: manifestURL, options: .atomic)
    }

    private func sanitizeID(_ id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scaled = id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let joined = String(scaled)
        return joined.isEmpty ? UUID().uuidString : joined
    }
}

enum SkillStoreError: Error, LocalizedError, Equatable {
    case alreadyInstalled(String)
    case missingSkillBody
    case hub(String)

    var errorDescription: String? {
        switch self {
        case .alreadyInstalled(let id): return "Skill already installed: \(id)"
        case .missingSkillBody: return "Missing SKILL.md"
        case .hub(let message): return message
        }
    }
}
