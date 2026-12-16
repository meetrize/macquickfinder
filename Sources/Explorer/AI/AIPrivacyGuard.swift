import Foundation

enum AIPrivacyGuard {
    private static let keywords = [
        "合同", "工资", "身份证", "财务", "发票", "银行", "密码", "社保",
        "contract", "salary", "passport", "finance", "invoice", "password", "ssn", "tax",
    ]

    static func sensitivePaths(in paths: [String]) -> [String] {
        paths.filter { path in
            let lower = path.lowercased()
            return keywords.contains { lower.contains($0.lowercased()) }
        }
    }

    static func shouldWarn(paths: [String]) -> Bool {
        !sensitivePaths(in: paths).isEmpty
    }
}
