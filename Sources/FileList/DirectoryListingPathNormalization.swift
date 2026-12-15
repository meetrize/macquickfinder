import Foundation

/// 目录 listing 路径键统一：去尾部 `/`、标准化、解析符号链接，避免 `/tmp` 与 `/private/tmp` 对不上。
public enum DirectoryListingPathNormalization {
    /// 仅 `standardizingPath`（不解析符号链接）。
    public static func standardize(_ path: String) -> String {
        (path as NSString).standardizingPath
    }

    /// 解析符号链接后的规范路径。
    public static func canonicalPath(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        return URL(fileURLWithPath: path)
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
    }

    /// 标准化后再做 NFC，供跨进程 / 外部选中路径比对。
    public static func nfcStandardized(_ path: String) -> String {
        standardize(path).precomposedStringWithCanonicalMapping
    }
}
