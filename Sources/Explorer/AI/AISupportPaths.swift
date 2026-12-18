import Foundation

/// Application Support 下 AI 相关路径（与 `AISessionStore` / `AIProviderStore` 一致）。
enum AISupportPaths {
    static let supportFolderName = "Explorer"
    static let socketFileName = "ai.sock"
    static let sessionsFileName = "ai-sessions.json"
    static let providersFileName = "ai-providers.json"
    static let apiKeysFileName = "ai-api-keys.json"
    static let bundleIdentifier = "com.explorer.app"

    static var applicationSupportDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return support.appendingPathComponent(supportFolderName, isDirectory: true)
    }

    static var socketPath: String {
        applicationSupportDirectory.appendingPathComponent(socketFileName).path
    }

    static var sessionsURL: URL {
        applicationSupportDirectory.appendingPathComponent(sessionsFileName)
    }

    static var providersURL: URL {
        applicationSupportDirectory.appendingPathComponent(providersFileName)
    }

    static var apiKeysURL: URL {
        applicationSupportDirectory.appendingPathComponent(apiKeysFileName)
    }

    /// 本机 Skills 安装根：`…/Explorer/AI/Skills/`。
    static var skillsDirectory: URL {
        applicationSupportDirectory
            .appendingPathComponent("AI", isDirectory: true)
            .appendingPathComponent("Skills", isDirectory: true)
    }

    static var skillCatalogURL: URL {
        applicationSupportDirectory
            .appendingPathComponent("AI", isDirectory: true)
            .appendingPathComponent("skill-catalog.json")
    }

    static func ensureSupportDirectory() {
        let dir = applicationSupportDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
