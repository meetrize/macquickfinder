import Foundation

/// Output Job 失败 → AI 解释用的 prompt 组装（便于单测）。
enum AIExplainFailure {
    static func buildPrompt(
        cwd: String,
        command: String,
        exitCode: Int,
        stderr: String,
        stdout: String
    ) -> String {
        L10n.AI.Explain.prompt(
            cwd: cwd,
            command: command,
            exitCode: exitCode,
            stderr: stderr,
            stdout: stdout
        )
    }
}
