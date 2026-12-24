import SwiftUI

/// 对话内展示当前 TAP 验收步骤进度。
struct AITaskAcceptanceProgressView: View {
    @EnvironmentObject private var chat: AIChatController

    var body: some View {
        if chat.isTaskAcceptanceEffectivelyEnabled, let plan = chat.activeAcceptancePlan {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                    Text(L10n.AI.Acceptance.progressTitle)
                        .font(.system(size: 11, weight: .semibold))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(AITaskAcceptanceTemplates.kindTitle(plan.kind))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(L10n.AI.Acceptance.roundLabel(plan.round, plan.maxRounds))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Button {
                        chat.clearAcceptancePlan()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.AI.Acceptance.dismissProgress)
                    .accessibilityLabel(L10n.AI.Acceptance.dismissProgress)
                }

                Text(plan.goal)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.steps) { step in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: iconName(for: step.status))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(color(for: step.status))
                                .frame(width: 12)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(step.title)
                                    .font(.system(size: 11))
                                if let detail = step.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }

                if plan.isComplete || plan.didFinalize {
                    Text(L10n.AI.Acceptance.statusComplete)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.green)
                } else if plan.isExhausted {
                    Text(L10n.AI.Acceptance.statusExhausted)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                } else if plan.hasFailedStep {
                    Text(L10n.AI.Acceptance.statusNeedsFix)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func iconName(for status: AITaskAcceptanceStepStatus) -> String {
        switch status {
        case .pending: return "circle"
        case .running: return "circle.dotted"
        case .passed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        }
    }

    private func color(for status: AITaskAcceptanceStepStatus) -> Color {
        switch status {
        case .pending: return .secondary
        case .running: return .accentColor
        case .passed: return .green
        case .failed: return .orange
        case .skipped: return .secondary
        }
    }
}
