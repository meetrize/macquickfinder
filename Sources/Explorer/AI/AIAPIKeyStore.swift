import Foundation

/// API Key 落盘：`~/Library/Application Support/Explorer/ai-api-keys.json`。
/// 避免钥匙串冷启动弹密码；重装 App 后 Application Support 仍在即可复用。
enum AIAPIKeyStore {
    private struct Payload: Codable {
        var keys: [String: String]
    }

    enum StoreError: Error {
        case encodingFailed
        case writeFailed
    }

    static func defaultURL(fileManager: FileManager = .default) -> URL {
        AISupportPaths.apiKeysURL
    }

    static func saveAPIKey(_ key: String, account: String, fileURL: URL) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        var map = loadMap(fileURL: fileURL)
        if trimmed.isEmpty {
            map.removeValue(forKey: account)
        } else {
            map[account] = trimmed
        }
        try writeMap(map, fileURL: fileURL)
    }

    static func loadAPIKey(account: String, fileURL: URL) -> String? {
        let map = loadMap(fileURL: fileURL)
        guard let existing = map[account], !existing.isEmpty else { return nil }
        return existing
    }

    static func deleteAPIKey(account: String, fileURL: URL) throws {
        var map = loadMap(fileURL: fileURL)
        map.removeValue(forKey: account)
        try writeMap(map, fileURL: fileURL)
    }

    // MARK: - File IO

    private static func loadMap(fileURL: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else {
            return [:]
        }
        return payload.keys
    }

    private static func writeMap(_ map: [String: String], fileURL: URL) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let payload = Payload(keys: map)
        guard let data = try? JSONEncoder().encode(payload) else {
            throw StoreError.encodingFailed
        }
        do {
            try data.write(to: fileURL, options: [.atomic])
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw StoreError.writeFailed
        }
    }
}
