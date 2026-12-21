import CommonCrypto
import Foundation

/// 腾讯云元宝搜索 SearchPro（TC3-HMAC-SHA256）。
/// 文档：https://cloud.tencent.com/document/product/1806/121811
enum YuanbaoSearchClient {
    static let host = "wsa.tencentcloudapi.com"
    static let service = "wsa"
    static let action = "SearchPro"
    static let version = "2025-05-08"

    struct Credentials: Sendable {
        var secretID: String
        var secretKey: String
    }

    static func credentialsFromStore() -> Credentials? {
        guard let id = YuanbaoCredentialsStore.loadSecretID(), !id.isEmpty,
              let key = YuanbaoCredentialsStore.loadSecretKey(), !key.isEmpty else {
            return nil
        }
        return Credentials(secretID: id, secretKey: key)
    }

    /// 通用搜索 → `AIToolResult`。
    static func search(
        query: String,
        maxResults: Int,
        runtime: WebSearchRuntimeConfig,
        credentials: Credentials? = nil,
        industry: String? = nil,
        freshness: String? = nil
    ) async throws -> AIToolResult {
        guard let creds = credentials ?? credentialsFromStore() else {
            return .failure(L10n.Settings.AI.WebResearch.yuanbaoMissing)
        }
        var payload: [String: Any] = [
            "Query": query,
            "Cnt": clampedCnt(maxResults),
        ]
        if let industry, !industry.isEmpty {
            payload["Industry"] = industry
        }
        if let freshness, !freshness.isEmpty {
            payload["Freshness"] = freshness
        }
        if runtime.yuanbaoOpenSummary {
            payload["Switch"] = "open_summary"
        }

        let (data, http) = try await signedPOST(payload: payload, credentials: creds, runtime: runtime)
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(data: data, encoding: .utf8).map { String($0.prefix(300)) } ?? ""
            return .failure("Yuanbao HTTP \(http.statusCode): \(snippet)")
        }
        return try parseSearchResponse(data, maxResults: maxResults, query: query)
    }

    /// 连通测试：短查询，不抛业务失败以外的网络错误。
    static func connectivityTest(runtime: WebSearchRuntimeConfig) async -> Result<String, Error> {
        do {
            let result = try await search(
                query: "今天北京天气",
                maxResults: 3,
                runtime: runtime
            )
            if result.ok {
                return .success("OK · \(result.sources.count) hits")
            }
            return .failure(NSError(
                domain: "Yuanbao",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: result.errorMessage ?? result.rawForModel]
            ))
        } catch {
            return .failure(error)
        }
    }

    // MARK: - TC3

    private static func signedPOST(
        payload: [String: Any],
        credentials: Credentials,
        runtime: WebSearchRuntimeConfig
    ) async throws -> (Data, HTTPURLResponse) {
        let body = try JSONSerialization.data(withJSONObject: payload, options: [])
        let timestamp = Int(Date().timeIntervalSince1970)
        let date = utcDateString(timestamp: timestamp)
        let contentType = "application/json; charset=utf-8"
        let hashedPayload = sha256Hex(body)
        let canonicalHeaders =
            "content-type:\(contentType)\n" +
            "host:\(host)\n" +
            "x-tc-action:\(action.lowercased())\n"
        let signedHeaders = "content-type;host;x-tc-action"
        let canonicalRequest = [
            "POST",
            "/",
            "",
            canonicalHeaders,
            signedHeaders,
            hashedPayload,
        ].joined(separator: "\n")
        let credentialScope = "\(date)/\(service)/tc3_request"
        let stringToSign = [
            "TC3-HMAC-SHA256",
            "\(timestamp)",
            credentialScope,
            sha256Hex(Data(canonicalRequest.utf8)),
        ].joined(separator: "\n")
        let signature = tc3Signature(
            secretKey: credentials.secretKey,
            date: date,
            stringToSign: stringToSign
        )
        let authorization =
            "TC3-HMAC-SHA256 Credential=\(credentials.secretID)/\(credentialScope), " +
            "SignedHeaders=\(signedHeaders), Signature=\(signature)"

        guard let url = URL(string: "https://\(host)/") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = TimeInterval(min(20, max(8, runtime.lightTimeoutSeconds)))
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(host, forHTTPHeaderField: "Host")
        request.setValue(action, forHTTPHeaderField: "X-TC-Action")
        request.setValue(version, forHTTPHeaderField: "X-TC-Version")
        request.setValue("\(timestamp)", forHTTPHeaderField: "X-TC-Timestamp")
        request.setValue(authorization, forHTTPHeaderField: "Authorization")

        let session = WebResearchHTTPClient.session(for: runtime)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    private static func tc3Signature(secretKey: String, date: String, stringToSign: String) -> String {
        let secretDate = hmacSHA256(key: Data("TC3\(secretKey)".utf8), message: date)
        let secretService = hmacSHA256(key: secretDate, message: service)
        let secretSigning = hmacSHA256(key: secretService, message: "tc3_request")
        return hmacSHA256(key: secretSigning, message: stringToSign).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Parse

    private static func parseSearchResponse(
        _ data: Data,
        maxResults: Int,
        query: String
    ) throws -> AIToolResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["Response"] as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        if let error = response["Error"] as? [String: Any] {
            let code = error["Code"] as? String ?? "?"
            let message = error["Message"] as? String ?? String(describing: error)
            return .failure("Yuanbao \(code): \(message)")
        }
        let pages = response["Pages"] as? [Any] ?? []
        var sources: [AIToolSource] = []
        var lines: [String] = ["<search_results>"]
        for (idx, page) in pages.enumerated() {
            if sources.count >= max(1, maxResults) { break }
            guard let obj = decodePage(page) else { continue }
            let title = stringValue(obj["title"]) ?? "Result \(idx + 1)"
            let url = stringValue(obj["url"]) ?? ""
            let passage = stringValue(obj["passage"])
                ?? stringValue(obj["content"])
                ?? ""
            let site = stringValue(obj["site"]) ?? ""
            let snippet = [site.isEmpty ? nil : site, passage]
                .compactMap { $0 }
                .joined(separator: " · ")
            guard !url.isEmpty || !passage.isEmpty else { continue }
            let source = AIToolSource(
                title: title,
                url: url.isEmpty ? "https://wsa.tencentcloudapi.com/#\(idx)" : url,
                snippet: String(snippet.prefix(280))
            )
            sources.append(source)
            lines.append("[\(sources.count)] \(title)")
            if !url.isEmpty { lines.append("URL: \(url)") }
            if !snippet.isEmpty { lines.append(snippet) }
            lines.append("")
        }
        lines.append("</search_results>")
        lines.append("Source: Tencent Yuanbao SearchPro (query=\(query))")
        guard !sources.isEmpty else {
            return .failure("Yuanbao empty results for: \(query)")
        }
        return .success(
            sources: sources,
            snippets: sources.map(\.snippet),
            rawForModel: lines.joined(separator: "\n")
        )
    }

    private static func decodePage(_ page: Any) -> [String: Any]? {
        if let dict = page as? [String: Any] { return dict }
        if let s = page as? String, let data = s.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return nil
    }

    private static func stringValue(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    private static func clampedCnt(_ maxResults: Int) -> Int {
        let allowed = [10, 20, 30, 40, 50]
        let want = max(10, maxResults)
        return allowed.first(where: { $0 >= want }) ?? 50
    }

    // MARK: - Crypto helpers

    private static func utcDateString(timestamp: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    /// 单测钩子：暴露 sha256 hex。
    enum TestHooks {
        static func sha256Hex(_ data: Data) -> String { YuanbaoSearchClient.sha256Hex(data) }
    }

    private static func sha256Hex(_ data: Data) -> String {
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { buffer in
            _ = CC_SHA256(buffer.baseAddress, CC_LONG(buffer.count), &hash)
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    private static func hmacSHA256(key: Data, message: String) -> Data {
        let messageData = Data(message.utf8)
        var mac = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        key.withUnsafeBytes { keyBuf in
            messageData.withUnsafeBytes { msgBuf in
                CCHmac(
                    CCHmacAlgorithm(kCCHmacAlgSHA256),
                    keyBuf.baseAddress,
                    key.count,
                    msgBuf.baseAddress,
                    messageData.count,
                    &mac
                )
            }
        }
        return Data(mac)
    }
}
