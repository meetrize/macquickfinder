import SwiftUI

struct AISuggestedActionsView: View {
    @Binding var suggestions: [AIFileActionSuggestion]
    let cwd: String
    var onApplied: (() -> Void)?

    @ObservedObject private var chat = AIChatController.shared
    @State private var allowFutureWithoutApproval = false
    @State private var didAttemptAutoApply = false

    private var pendingCount: Int {
        suggestions.filter { $0.selected && $0.status == .pending }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.AI.Actions.title)
                .font(.system(size: 11, weight: .semibold))

            ForEach($suggestions) { $item in
                HStack(alignment: .top, spacing: 6) {
                    Toggle("", isOn: $item.selected)
                        .labelsHidden()
                        .disabled(item.status != .pending)
                    Text(item.displaySummary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(statusColor(item.status))
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
            }

            HStack(alignment: .center, spacing: 10) {
                Button(L10n.AI.Actions.applySelected) {
                    applySelected(rememberAllowWithoutApproval: allowFutureWithoutApproval)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(pendingCount == 0)

                if chat.requireActionApproval {
                    Toggle(isOn: $allowFutureWithoutApproval) {
                        Text(L10n.AI.Actions.allowWithoutApproval)
                            .font(.system(size: 10))
                    }
                    .toggleStyle(.checkbox)
                    .help(L10n.AI.Actions.allowWithoutApprovalHelp)
                }

                if suggestions.contains(where: {
                    if case .applied = $0.status { return true }
                    return false
                }) {
                    Text(L10n.AI.Actions.appliedHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
        .onAppear {
            autoApplyIfAllowed()
        }
        .onChange(of: chat.requireActionApproval) { requiresApproval in
            if !requiresApproval {
                didAttemptAutoApply = false
                autoApplyIfAllowed()
            }
        }
    }

    private func applySelected(rememberAllowWithoutApproval: Bool) {
        if rememberAllowWithoutApproval {
            chat.requireActionApproval = false
            allowFutureWithoutApproval = false
        }
        suggestions = AIActionApplier.apply(
            suggestions,
            cwd: cwd,
            requireApproval: chat.requireActionApproval
        )
        onApplied?()
    }

    private func autoApplyIfAllowed() {
        guard !chat.requireActionApproval else { return }
        guard !didAttemptAutoApply else { return }
        guard pendingCount > 0 else { return }
        didAttemptAutoApply = true
        suggestions = AIActionApplier.apply(
            suggestions,
            cwd: cwd,
            requireApproval: false
        )
        onApplied?()
    }

    private func statusColor(_ status: AIFileActionSuggestion.ApplyStatus) -> Color {
        switch status {
        case .pending:
            return Color.accentColor
        case .applied:
            return Color.green
        case .failed:
            return Color.red
        case .skipped:
            return Color.secondary
        }
    }
}
