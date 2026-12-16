import Combine
import Foundation

/// 会话与消息持久化（首版 JSON；后续可迁 SQLite 而不改上层 API）。
@MainActor
final class AISessionStore: ObservableObject {
    static let shared = AISessionStore()

    @Published private(set) var sessions: [AIChatSession] = []

    private let fileManager: FileManager
    private let storageURL: URL
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()

    init(fileManager: FileManager = .default, storageURL: URL? = nil) {
        self.fileManager = fileManager
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let dir = support.appendingPathComponent("Explorer", isDirectory: true)
            self.storageURL = dir.appendingPathComponent("ai-sessions.json")
        }
        load()
    }

    func session(id: UUID) -> AIChatSession? {
        sessions.first { $0.id == id }
    }

    @discardableResult
    func createSession(title: String = "", sourceTag: String = "interactive") -> AIChatSession {
        let session = AIChatSession(title: title, sourceTag: sourceTag)
        sessions.insert(session, at: 0)
        persist()
        return session
    }

    func upsert(_ session: AIChatSession, persistToDisk: Bool = true) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        sessions.sort { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            return lhs.updatedAt > rhs.updatedAt
        }
        objectWillChange.send()
        if persistToDisk {
            persist()
        }
    }

    func appendMessage(_ message: AIChatMessage, to sessionID: UUID) {
        guard var session = session(id: sessionID) else { return }
        session.messages.append(message)
        session.updatedAt = Date()
        if session.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           message.role == .user {
            let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            session.title = text.count <= 36 ? text : String(text.prefix(36)) + "…"
        }
        upsert(session)
    }

    func updateMessage(
        id: UUID,
        in sessionID: UUID,
        content: String,
        tokenUsageJSON: String? = nil,
        persistToDisk: Bool = true
    ) {
        guard var session = session(id: sessionID),
              let index = session.messages.firstIndex(where: { $0.id == id })
        else { return }
        session.messages[index].content = content
        if let tokenUsageJSON {
            session.messages[index].tokenUsageJSON = tokenUsageJSON
        }
        session.updatedAt = Date()
        upsert(session, persistToDisk: persistToDisk)
    }

    func flushToDisk() {
        persist()
    }

    /// CLI 兜底写入后，App 重新加载磁盘会话。
    func reloadFromDisk() {
        load()
        objectWillChange.send()
    }

    func deleteSession(id: UUID) {
        sessions.removeAll { $0.id == id }
        persist()
    }

    func renameSession(id: UUID, title: String) {
        guard var session = session(id: id) else { return }
        session.title = title
        session.updatedAt = Date()
        upsert(session)
    }

    func setPinned(id: UUID, pinned: Bool) {
        guard var session = session(id: id) else { return }
        session.pinned = pinned
        upsert(session)
    }

    /// 按标题 / 来源 / 消息正文过滤（用于历史搜索）。
    func sessionsMatching(_ query: String) -> [AIChatSession] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return sessions }
        return sessions.filter { session in
            if session.displayTitle.lowercased().contains(needle) { return true }
            if session.sourceTag.lowercased().contains(needle) { return true }
            if AISourceTagDisplay.label(for: session.sourceTag).lowercased().contains(needle) {
                return true
            }
            return session.messages.contains { $0.content.lowercased().contains(needle) }
        }
    }

    // MARK: - Persistence

    private struct Payload: Codable {
        var sessions: [AIChatSession]
    }

    private func load() {
        ensureDirectory()
        guard let data = try? Data(contentsOf: storageURL),
              let payload = try? decoder.decode(Payload.self, from: data)
        else {
            sessions = []
            return
        }
        sessions = payload.sessions.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private func persist() {
        ensureDirectory()
        let payload = Payload(sessions: sessions)
        guard let data = try? encoder.encode(payload) else { return }
        try? data.write(to: storageURL, options: [.atomic])
    }

    private func ensureDirectory() {
        let dir = storageURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
