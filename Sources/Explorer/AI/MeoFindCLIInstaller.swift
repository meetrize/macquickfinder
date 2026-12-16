import Foundation

enum MeoFindCLIInstaller {
    enum InstallError: LocalizedError {
        case bundledBinaryMissing
        case createDirectoryFailed(String)
        case symlinkFailed(String)

        var errorDescription: String? {
            switch self {
            case .bundledBinaryMissing:
                return L10n.Settings.AI.installCLIMissingBinary
            case .createDirectoryFailed(let path):
                return L10n.Settings.AI.installCLIFailed(path)
            case .symlinkFailed(let path):
                return L10n.Settings.AI.installCLIFailed(path)
            }
        }
    }

    static var localBinDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
    }

    static var symlinkURL: URL {
        localBinDirectory.appendingPathComponent("meofind")
    }

    /// App 包内 `Contents/Resources/bin/meofind`。
    static func bundledCLIURL() -> URL? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let candidate = resources.appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("meofind")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }

    static func isInstalled() -> Bool {
        let link = symlinkURL
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: link.path),
              attrs[.type] as? FileAttributeType == .typeSymbolicLink
                || FileManager.default.isExecutableFile(atPath: link.path)
        else { return false }
        return true
    }

    @discardableResult
    static func install() throws -> URL {
        guard let source = bundledCLIURL() else {
            throw InstallError.bundledBinaryMissing
        }
        let fm = FileManager.default
        let dir = localBinDirectory
        if !fm.fileExists(atPath: dir.path) {
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            } catch {
                throw InstallError.createDirectoryFailed(dir.path)
            }
        }
        let dest = symlinkURL
        if fm.fileExists(atPath: dest.path) {
            try? fm.removeItem(at: dest)
        }
        do {
            try fm.createSymbolicLink(at: dest, withDestinationURL: source)
        } catch {
            throw InstallError.symlinkFailed(dest.path)
        }
        return dest
    }
}
