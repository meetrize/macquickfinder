import Foundation

enum SnippetDefaults {
    static let shellInterpreter = "/bin/zsh"
    static let bashInterpreter = "/bin/bash"
    static let hidesUnavailableSnippets = true
    static let schemaVersion = 1
    static let maxImportCount = 500

    /// 允许的 Shell 解释器（导入 / 执行双向夹紧，拒绝任意路径）。
    static let allowedShellInterpreters: Set<String> = [
        shellInterpreter,
        bashInterpreter
    ]

    /// 将任意 interpreter 规范到白名单；未知值回落 `/bin/zsh`。
    static func resolveShellInterpreter(_ raw: String?) -> String {
        guard let raw else { return shellInterpreter }
        let standardized = (raw as NSString).standardizingPath
        if allowedShellInterpreters.contains(raw) || allowedShellInterpreters.contains(standardized) {
            return allowedShellInterpreters.contains(raw) ? raw : standardized
        }
        return shellInterpreter
    }

    /// 输出面板底部续跑命令时使用的默认 zsh Snippet（无绑定 Snippet 的 Job 亦可执行）。
    static var inPlaceShellSnippet: Snippet {
        Snippet(
            name: L10n.Dock.Panel.terminal,
            scriptType: .shell,
            scope: .anytime,
            content: "",
            interpreter: shellInterpreter
        )
    }
}
