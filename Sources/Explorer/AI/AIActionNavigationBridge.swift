import AppKit
import Foundation

extension Notification.Name {
    /// userInfo: `path` (String) — 跳转到目录（文件则打开其所在目录）。
    static let aiActionNavigate = Notification.Name("explorer.aiActionNavigate")
    /// userInfo: `paths` ([String]) — 在主窗口选中路径集合。
    static let aiActionSelect = Notification.Name("explorer.aiActionSelect")
    /// userInfo: `path` (String) — 在当前窗选中文件并打开预览面板。
    static let aiActionOpenInPreview = Notification.Name("explorer.aiActionOpenInPreview")
}

/// AI 本机 navigate / select / reveal / open-in-preview 与 Explorer 窗口的桥接。
@MainActor
enum AIActionNavigationBridge {
    private static let pathKey = "path"
    private static let pathsKey = "paths"

    static func requestNavigate(path: String) throws {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BridgeError.invalidPaths }
        guard hasExplorerWindow else { throw BridgeError.noExplorerWindow }
        NotificationCenter.default.post(
            name: .aiActionNavigate,
            object: nil,
            userInfo: [pathKey: trimmed]
        )
    }

    static func requestSelect(paths: [String]) throws {
        let cleaned = paths
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { throw BridgeError.invalidPaths }
        guard hasExplorerWindow else { throw BridgeError.noExplorerWindow }
        NotificationCenter.default.post(
            name: .aiActionSelect,
            object: nil,
            userInfo: [pathsKey: cleaned]
        )
    }

    /// 本窗选中文件并打开/聚焦预览面板（不经 NSWorkspace，避免 MeoFind 自开自跳）。
    static func requestOpenInPreview(path: String) throws {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BridgeError.invalidPaths }
        let standardized = (trimmed as NSString).standardizingPath
        guard FileManager.default.fileExists(atPath: standardized) else {
            throw BridgeError.invalidPaths
        }
        guard hasExplorerWindow else { throw BridgeError.noExplorerWindow }
        NotificationCenter.default.post(
            name: .aiActionOpenInPreview,
            object: nil,
            userInfo: [pathKey: standardized]
        )
    }

    static func reveal(paths: [String]) throws {
        let urls = paths
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: ($0 as NSString).standardizingPath) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { throw BridgeError.invalidPaths }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func path(from notification: Notification) -> String? {
        notification.userInfo?[pathKey] as? String
    }

    static func paths(from notification: Notification) -> [String] {
        notification.userInfo?[pathsKey] as? [String] ?? []
    }

    private static var hasExplorerWindow: Bool {
        ExplorerWindowTabCenter.shared.hasRegisteredWindows
            || NSApp.windows.contains { $0.isVisible && !($0 is NSPanel) }
    }

    enum BridgeError: LocalizedError, Equatable {
        case invalidPaths
        case noExplorerWindow

        var errorDescription: String? {
            switch self {
            case .invalidPaths: return L10n.AI.Actions.invalidPaths
            case .noExplorerWindow: return L10n.AI.Actions.noExplorerWindow
            }
        }
    }
}
