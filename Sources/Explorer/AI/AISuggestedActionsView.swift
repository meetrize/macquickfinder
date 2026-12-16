import SwiftUI

struct AISuggestedActionsView: View {
    @Binding var suggestions: [AIFileActionSuggestion]
    let cwd: String
    var onApplied: (() -> Void)?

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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.summary)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                        statusLabel(item.status)
                    }
                    Spacer(minLength: 0)
                }
            }

            HStack {
                Button(L10n.AI.Actions.applySelected) {
                    suggestions = AIActionApplier.apply(suggestions, cwd: cwd)
                    onApplied?()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(pendingCount == 0)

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
    }

    @ViewBuilder
    private func statusLabel(_ status: AIFileActionSuggestion.ApplyStatus) -> some View {
        switch status {
        case .pending:
            EmptyView()
        case .applied:
            Text(L10n.AI.Actions.statusApplied)
                .font(.system(size: 10))
                .foregroundStyle(.green)
        case .failed(let message):
            Text(L10n.AI.Actions.statusFailed(message))
                .font(.system(size: 10))
                .foregroundStyle(.red)
        case .skipped:
            Text(L10n.AI.Actions.statusSkipped)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}
