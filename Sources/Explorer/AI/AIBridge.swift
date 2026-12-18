import AppKit
import Foundation
import FileList

/// 空白区右键菜单的 AppKit target（NSMenuItem 需要 NSObject）。
@MainActor
final class BlankMenuAITarget: NSObject {
    static let shared = BlankMenuAITarget()

    @objc func askAboutDirectory(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        AIBridge.askAboutDirectory(path)
    }

    @objc func organizeDirectory(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        AIBridge.suggestOrganize(directoryPath: path)
    }
}

/// 预览 / Output / 右键等非 AI 面板入口的统一跳转。
@MainActor
enum AIBridge {
    @discardableResult
    static func focusAIPanel() -> DockFocusResult {
        if let layout = ActiveWindowLayoutCenter.shared.keyWindowLayout {
            return layout.focusOrCreatePanel(.ai, defaultRegion: .bottom)
        }
        return .rejected
    }

    static func sendPrompt(_ text: String, attachmentPaths: [String] = []) {
        focusAIPanel()
        ActiveWindowAICenter.shared.resolveChat().sendExternalPrompt(text, attachmentPaths: attachmentPaths)
    }

    static func sendPreviewSelection(_ text: String, filePath: String?) {
        let clipped = text.count > 12_000 ? String(text.prefix(12_000)) + "\n…" : text
        var prompt = L10n.AI.Preview.sendPrompt(clipped)
        if let filePath, !filePath.isEmpty {
            prompt = L10n.AI.Preview.sendPromptWithPath(filePath, clipped)
        }
        sendPrompt(prompt)
    }

    static func compareItems(_ items: [FileItem]) {
        guard items.count == 2 else { return }
        let paths = items.map(\.id)
        let prompt = L10n.AI.Compare.prompt(paths[0], paths[1])
        sendPrompt(prompt, attachmentPaths: paths)
    }

    static func suggestOrganize(directoryPath: String) {
        let prompt = L10n.AI.Organize.prompt(directoryPath)
        sendPrompt(prompt, attachmentPaths: [directoryPath])
    }

    static func askAboutDirectory(_ path: String) {
        let prompt = L10n.AI.Directory.askPrompt(path)
        sendPrompt(prompt, attachmentPaths: [path])
    }

    static func optimizeScript(_ script: String) {
        let prompt = L10n.AI.Recording.optimizePrompt(script)
        sendPrompt(prompt)
    }
}
