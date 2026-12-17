import SwiftUI

/// 挂在助手气泡下的本机执行回执（非「你」气泡）。
struct AILocalActionResultView: View {
    let message: AIChatMessage
    var cwd: String = ""
    var selectedPaths: [String] = []
    var showsContinueButton: Bool = true

    @ObservedObject private var chat = AIChatController.shared
    @State private var isExpanded = false

    private var status: AILocalActionStatus {
        message.localActionStatus ?? .ok
    }

    private var needsContinue: Bool {
        switch status {
        case .failed, .skipped, .mixed: return true
        case .ok: return false
        }
    }

    private var previewLines: String {
        let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.components(separatedBy: .newlines)
        if isExpanded || lines.count <= 6 {
            return text
        }
        return lines.prefix(6).joined(separator: "\n") + "\n…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
                Text(L10n.AI.Actions.localResultTitle)
                    .font(.system(size: 11, weight: .semibold))
                Text(statusLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(statusColor)
                Spacer(minLength: 0)
            }

            Text(previewLines)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.85))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                if message.content.components(separatedBy: .newlines).count > 6 {
                    Button(isExpanded
                           ? L10n.AI.Actions.localResultCollapse
                           : L10n.AI.Actions.localResultExpand) {
                        isExpanded.toggle()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                }

                if showsContinueButton, needsContinue, !chat.isStreaming {
                    Button(L10n.AI.Actions.askAIContinue) {
                        chat.continueFromLocalActionResult(
                            message,
                            cwd: cwd,
                            selectedPaths: selectedPaths
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(status == .failed || status == .mixed ? .orange : .accentColor)
                }

                Spacer(minLength: 0)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(statusColor.opacity(0.35), lineWidth: 1)
        )
    }

    private var statusColor: Color {
        switch status {
        case .ok: return .green
        case .failed: return .red
        case .skipped: return .secondary
        case .mixed: return .orange
        }
    }

    private var statusLabel: String {
        switch status {
        case .ok: return L10n.AI.Actions.localStatusOK
        case .failed: return L10n.AI.Actions.localStatusFailed
        case .skipped: return L10n.AI.Actions.localStatusSkipped
        case .mixed: return L10n.AI.Actions.localStatusMixed
        }
    }
}
