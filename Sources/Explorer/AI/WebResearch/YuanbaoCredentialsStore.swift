import Foundation

/// 元宝搜索 SecretId / SecretKey（落盘 Application Support，不进 git / runtime JSON）。
enum YuanbaoCredentialsStore {
    static let secretIDAccount = "yuanbao.wsa.secret_id"
    static let secretKeyAccount = "yuanbao.wsa.secret_key"

    static var fileURL: URL { AISupportPaths.apiKeysURL }

    static func loadSecretID() -> String? {
        AIAPIKeyStore.loadAPIKey(account: secretIDAccount, fileURL: fileURL)
    }

    static func loadSecretKey() -> String? {
        AIAPIKeyStore.loadAPIKey(account: secretKeyAccount, fileURL: fileURL)
    }

    static func hasCredentials() -> Bool {
        guard let id = loadSecretID(), !id.isEmpty,
              let key = loadSecretKey(), !key.isEmpty else {
            return false
        }
        return true
    }

    static func save(secretID: String, secretKey: String) throws {
        try AIAPIKeyStore.saveAPIKey(secretID, account: secretIDAccount, fileURL: fileURL)
        try AIAPIKeyStore.saveAPIKey(secretKey, account: secretKeyAccount, fileURL: fileURL)
    }

    static func clear() throws {
        try AIAPIKeyStore.deleteAPIKey(account: secretIDAccount, fileURL: fileURL)
        try AIAPIKeyStore.deleteAPIKey(account: secretKeyAccount, fileURL: fileURL)
    }
}
