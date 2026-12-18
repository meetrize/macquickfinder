import Foundation

/// 将供应商 HTTP 错误体转成面向用户的可读文案（不展示原始 JSON）。
enum AIProviderHTTPErrorPresenter {
    struct ParsedError: Equatable {
        var message: String?
        var type: String?
        var code: String?
    }

    static func userMessage(status: Int, body: String) -> String {
        let parsed = parse(body)
        let cleaned = cleanedMessage(parsed?.message)
        let haystack = [
            parsed?.code,
            parsed?.type,
            cleaned,
            body,
        ]
        .compactMap { $0?.lowercased() }
        .joined(separator: "\n")

        if matchesModelDisabled(haystack),
           let model = extractDisabledModelName(from: cleaned ?? body) {
            return L10n.AI.Chat.errorModelDisabled(model)
        }
        if matchesModelDisabled(haystack) {
            return L10n.AI.Chat.errorModelDisabledGeneric
        }

        if matchesRetired(haystack),
           let model = extractRetiredModelName(from: cleaned ?? body) {
            return L10n.AI.Chat.errorModelRetired(model)
        }

        if matchesFreeRateLimit(haystack) {
            return L10n.AI.Chat.errorRateLimitFree
        }
        if matchesRateLimit(haystack) || status == 429 {
            return L10n.AI.Chat.errorRateLimit
        }

        if matchesAuth(haystack) || status == 401 || status == 403 {
            return L10n.AI.Chat.errorAuth
        }

        if matchesQuota(haystack) || status == 402 {
            return L10n.AI.Chat.errorQuota
        }

        if matchesModelNotFound(haystack) || status == 404 {
            if let model = extractModelNotFoundName(from: cleaned ?? body) {
                return L10n.AI.Chat.errorModelNotFound(model)
            }
            return L10n.AI.Chat.errorModelNotFoundGeneric
        }

        if status >= 500 {
            return L10n.AI.Chat.errorServer
        }

        if let cleaned, !cleaned.isEmpty {
            return L10n.AI.Chat.errorProvider(cleaned)
        }

        return L10n.AI.Chat.errorHTTP(status)
    }

    static func parse(_ body: String) -> ParsedError? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        let errorObject: [String: Any]?
        if let nested = root["error"] as? [String: Any] {
            errorObject = nested
        } else if root["message"] != nil || root["code"] != nil {
            errorObject = root
        } else {
            errorObject = nil
        }
        guard let errorObject else { return nil }

        return ParsedError(
            message: stringValue(errorObject["message"]),
            type: stringValue(errorObject["type"]),
            code: stringValue(errorObject["code"])
        )
    }

    // MARK: - Matching

    private static func matchesModelDisabled(_ haystack: String) -> Bool {
        haystack.contains("model_disabled")
            || haystack.contains("model is disabled")
    }

    private static func matchesRetired(_ haystack: String) -> Bool {
        haystack.contains("has been retired")
            || haystack.contains("model_retired")
            || haystack.contains("no longer available")
    }

    private static func matchesFreeRateLimit(_ haystack: String) -> Bool {
        (haystack.contains("free model") || haystack.contains("free_model"))
            && (haystack.contains("too many requests")
                || haystack.contains("rate_limit")
                || haystack.contains("rate limit"))
    }

    private static func matchesRateLimit(_ haystack: String) -> Bool {
        haystack.contains("rate_limit")
            || haystack.contains("rate limit")
            || haystack.contains("too many requests")
            || haystack.contains("rate_limit_exceeded")
    }

    private static func matchesAuth(_ haystack: String) -> Bool {
        haystack.contains("invalid_api_key")
            || haystack.contains("authentication")
            || haystack.contains("unauthorized")
            || haystack.contains("incorrect api key")
            || haystack.contains("invalid api key")
    }

    private static func matchesQuota(_ haystack: String) -> Bool {
        haystack.contains("insufficient_quota")
            || haystack.contains("quota exceeded")
            || haystack.contains("billing")
            || haystack.contains("余额")
            || haystack.contains("额度")
    }

    private static func matchesModelNotFound(_ haystack: String) -> Bool {
        haystack.contains("model_not_found")
            || haystack.contains("does not exist")
            || haystack.contains("model not found")
            || haystack.contains("invalid model")
    }

    // MARK: - Extraction

    static func cleanedMessage(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if let regex = try? NSRegularExpression(
            pattern: #"\s*\(request_id:\s*[^)]+\)"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static func extractDisabledModelName(from text: String) -> String? {
        firstCapture(
            in: text,
            pattern: #"(?i)model\s+is\s+disabled:\s*([^\s(]+)"#
        )
    }

    static func extractRetiredModelName(from text: String) -> String? {
        firstCapture(
            in: text,
            pattern: #"(?i)model\s+([^\s]+)\s+has\s+been\s+retired"#
        )
    }

    static func extractModelNotFoundName(from text: String) -> String? {
        firstCapture(
            in: text,
            pattern: #"(?i)model[:\s]+['\"]?([^\s'\",]+)['\"]?\s+(?:not found|does not exist|is not)"#
        ) ?? firstCapture(
            in: text,
            pattern: #"(?i)(?:找不到|无效)模型[:：\s]*([^\s，,]+)"#
        )
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let capture = Range(match.range(at: 1), in: text)
        else { return nil }
        let value = String(text[capture]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func stringValue(_ any: Any?) -> String? {
        if let string = any as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = any as? NSNumber {
            return number.stringValue
        }
        return nil
    }
}
