import SwiftUI

struct AISuggestedActionsView: View {
    let messageID: UUID
    @Binding var suggestions: [AIFileActionSuggestion]
    let cwd: String
    var onApplied: (() -> Void)?

    @ObservedObject private var chat = AIChatController.shared
    @State private var allowFutureWithoutApproval = false
    /// 内联待确认（替代系统弹窗）。
    @State private var awaitingConfirmation = false
    @State private var isApplying = false

    private var pendingSelected: [AIFileActionSuggestion] {
        suggestions.filter { $0.selected && $0.status == .pending }
    }

    private var pendingCount: Int { pendingSelected.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.AI.Actions.title)
                .font(.system(size: 11, weight: .semibold))

            ForEach($suggestions) { $item in
                HStack(alignment: .top, spacing: 6) {
                    Toggle("", isOn: $item.selected)
                        .labelsHidden()
                        .disabled(item.status != .pending || awaitingConfirmation || isApplying)
                    Text(item.displaySummary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(statusColor(item.status))
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
            }

            if awaitingConfirmation {
                inlineConfirmationCard
            } else {
                actionBar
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
                awaitingConfirmation = false
                // 仅对「尚未尝试过」的消息自动应用一次；已取消/已跑过的不再重入。
                autoApplyIfAllowed()
            }
        }
    }

    private var actionBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Button(L10n.AI.Actions.applySelected) {
                requestApply(rememberAllowWithoutApproval: allowFutureWithoutApproval)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(pendingCount == 0 || isApplying)

            if isApplying {
                ProgressView()
                    .controlSize(.small)
            }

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

    private var inlineConfirmationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.AI.Actions.confirmTitle)
                        .font(.system(size: 12, weight: .semibold))
                    Text(L10n.AI.Actions.confirmMessage(pendingCount))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            Toggle(isOn: $allowFutureWithoutApproval) {
                Text(L10n.AI.Actions.allowWithoutApproval)
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
            .help(L10n.AI.Actions.allowWithoutApprovalHelp)

            HStack(spacing: 8) {
                Button(L10n.Action.cancel) {
                    // 用户明确取消确认：记为已尝试，避免切回 AI 面板后又自动弹。
                    awaitingConfirmation = false
                    allowFutureWithoutApproval = false
                    chat.markActionApplyAttempted(for: messageID)
                }
                .controlSize(.small)

                Button(L10n.AI.Actions.confirmProceed) {
                    let remember = allowFutureWithoutApproval
                    awaitingConfirmation = false
                    performApply(rememberAllowWithoutApproval: remember)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(.orange)

                Spacer(minLength: 0)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    private func requestApply(rememberAllowWithoutApproval: Bool) {
        guard pendingCount > 0 else { return }
        if rememberAllowWithoutApproval {
            chat.requireActionApproval = false
            allowFutureWithoutApproval = false
            performApply(rememberAllowWithoutApproval: false)
            return
        }
        if chat.requireActionApproval {
            awaitingConfirmation = true
            return
        }
        performApply(rememberAllowWithoutApproval: false)
    }

    private func performApply(rememberAllowWithoutApproval: Bool) {
        if rememberAllowWithoutApproval {
            chat.requireActionApproval = false
            allowFutureWithoutApproval = false
        }
        guard !isApplying else { return }
        // 先占坑：切标签重建视图时不会再次自动/手动重入同一消息。
        guard chat.beginActionApply(for: messageID, markAttempted: true) else { return }
        isApplying = true
        Task { @MainActor in
            defer {
                isApplying = false
                chat.endActionApply(for: messageID)
            }
            let updated = await AIActionApplier.executeSequentially(
                suggestions,
                cwd: cwd,
                relatedAssistantMessageID: messageID,
                onProgress: { next in
                    suggestions = next
                    chat.setActionSuggestions(next, for: messageID)
                }
            )
            suggestions = updated
            chat.setActionSuggestions(updated, for: messageID)
            onApplied?()
        }
    }

    private func autoApplyIfAllowed() {
        guard !chat.requireActionApproval else { return }
        // 仅本进程内刚流式完成的回复可自动应用；冷启动历史 / 已放弃任务不会进入。
        guard chat.isEligibleForAutoApply(messageID: messageID) else { return }
        guard pendingCount > 0 else { return }
        awaitingConfirmation = false
        performApply(rememberAllowWithoutApproval: false)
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
