import Foundation

/// 解压成员路径安全校验，防止 zip/tar slip（`../`、绝对路径写出目标目录）。
enum ArchiveMemberPathValidator {
    /// 环境变量名：加密 zip 的密码只经此传递，不写入 shell 命令字符串 / Job 记录。
    static let zipPasswordEnvironmentKey = "MEOFIND_ZIP_PASSWORD"

    static func isSafeMemberPath(_ member: String) -> Bool {
        let trimmed = member.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") { return false }
        // Windows 盘符绝对路径
        if trimmed.count >= 2 {
            let second = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 1)]
            if second == ":" { return false }
        }
        let separators = CharacterSet(charactersIn: "/\\")
        for component in trimmed.components(separatedBy: separators) where !component.isEmpty {
            if component == ".." { return false }
        }
        return true
    }

    static func assertSafeMembers(_ members: [String]) throws {
        for member in members {
            guard isSafeMemberPath(member) else {
                throw ArchiveOperationsError.unsafeArchiveMember(member)
            }
        }
    }

    /// 解压完成后扫描目标树：任何解析后落在 root 之外的路径视为 slip，并清空目标目录。
    static func assertExtractedTreeIsContained(in root: URL) throws {
        let fm = FileManager.default
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"

        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsPackageDescendants]
        ) else { return }

        while let item = enumerator.nextObject() as? URL {
            let resolved = item.resolvingSymlinksInPath().standardizedFileURL.path
            if resolved == rootPath { continue }
            guard resolved.hasPrefix(rootPrefix) else {
                try? fm.removeItem(at: root)
                throw ArchiveOperationsError.unsafeArchiveMember(item.lastPathComponent)
            }
        }
    }
}
