import SwiftUI

struct AISuggestedActionsView: View {
    let messageID: UUID
    @Binding var suggestions: [AIFileActionSuggestion]
    let cwd: String
    var onApplied: (() -> Void)?

    @EnvironmentObject private var chat: AIChatController
    /// 内联待确认（替代系统弹窗）。
    @State private var awaitingConfirmation = false
    @State private var isApplying = false

    private var pendingSelected: [AIFileActionSuggestion] {
        suggestions.filter { $0.selected && $0.status == .pending }
    }

    private var pendingCount: Int { pendingSelected.count }

    /// 选中待执行项中是否含疑似脱管的 shell。
    private var pendingDetachRisk: Bool {
        pendingSelected.contains { item in
            item.op == .shell && AIShellDetachRisk.detects(item.shellCommand)
        }
    }

    /// 「允许自动应用」= 关闭「应用前需要批准」（与设置页同步）。
    private var allowAutoApplyBinding: Binding<Bool> {
        Binding(
            get: { !chat.requireActionApproval },
            set: { chat.requireActionApproval = !$0 }
        )
    }

    /// 「允许无批准执行文件操作」= 关闭「文件操作前需要批准」。
    private var allowFileOpsWithoutApprovalBinding: Binding<Bool> {
        Binding(
            get: { !chat.requireFileOpApproval },
            set: { chat.requireFileOpApproval = !$0 }
        )
    }

    private var activeFileOpConfirmation: AIChatController.InlineFileOpConfirmation? {
        guard let pending = chat.pendingFileOpConfirmation else { return nil }
        if let related = pending.relatedAssistantMessageID {
            return related == messageID ? pending : nil
        }
        // 无关联消息时挂在当前正在应用的卡片上。
        return isApplying ? pending : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.AI.Actions.title)
                .font(.system(size: 11, weight: .semibold))

            ForEach($suggestions) { $item in
                HStack(alignment: .top, spacing: 6) {
                    Toggle("", isOn: $item.selected)
                        .labelsHidden()
                        .disabled(item.status != .pending || awaitingConfirmation || isApplying)
                    VStack(alignment: .leading, spacing: 2) {
                        if let httpURL = item.clickableHTTPURL {
                            Text(item.displayStatusLabel)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(statusColor(item.status))
                                .textSelection(.enabled)
                            AIClickableURLButton(
                                urlString: httpURL,
                                tint: item.status.isFailed ? .red : .accentColor
                            )
                        } else {
                            Text(item.displaySummary)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(statusColor(item.status))
                                .textSelection(.enabled)
                        }
                        if item.op == .shell,
                           item.status == .pending,
                           AIShellDetachRisk.detects(item.shellCommand) {
                            Text(L10n.AI.Processes.detachWarning)
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            if let fileConfirm = activeFileOpConfirmation {
                inlineFileOpConfirmationCard(fileConfirm)
            } else if awaitingConfirmation {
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
            autoApplyIfAllowed(userInitiated: false)
        }
        // LazyVStack / 流式结束后卡片才插入时，`.task` 比单次 onAppear 更稳。
        .task(id: messageID) {
            autoApplyIfAllowed(userInitiated: false)
        }
        .onChange(of: chat.requireActionApproval) { requiresApproval in
            if !requiresApproval {
                awaitingConfirmation = false
                // 用户刚勾选「允许自动应用」：立即执行本卡片待办，不要求「刚流式完成」资格。
                chat.reopenAutoApplyForUserToggle(messageID: messageID)
                autoApplyIfAllowed(userInitiated: true)
            }
        }
        .onChange(of: chat.isStreaming) { streaming in
            // 流式结束且已开启自动应用时补一次（避免 onAppear 早于资格写入）。
            if !streaming {
                autoApplyIfAllowed(userInitiated: false)
            }
        }
        .onChange(of: chat.autoApplySignal) { _ in
            autoApplyIfAllowed(userInitiated: false)
        }
        .onChange(of: chat.requireFileOpApproval) { requiresApproval in
            // 用户在覆盖确认卡勾选「允许无批准执行文件操作」：立即放行当前确认。
            if !requiresApproval, activeFileOpConfirmation != nil {
                chat.resolveFileOpConfirmation(true)
            }
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Button(L10n.AI.Actions.applySelected) {
                    requestApply()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(pendingCount == 0 || isApplying)

                if isApplying {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer(minLength: 0)

                if suggestions.contains(where: {
                    if case .applied = $0.status { return true }
                    return false
                }) {
                    Text(L10n.AI.Actions.appliedHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            // 始终可见：开启后自动应用；关闭后需手动确认。
            Toggle(isOn: allowAutoApplyBinding) {
                Text(L10n.AI.Actions.allowWithoutApproval)
                    .font(.system(size: 10))
            }
            .toggleStyle(.checkbox)
            .help(L10n.AI.Actions.allowWithoutApprovalHelp)
            .disabled(isApplying)
        }
    }

    private var inlineConfirmationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(pendingDetachRisk
                          ? L10n.AI.Processes.detachConfirmTitle
                          : L10n.AI.Actions.confirmTitle)
                        .font(.system(size: 12, weight: .semibold))
                    Text(pendingDetachRisk
                          ? L10n.AI.Processes.detachConfirmMessage
                          : L10n.AI.Actions.confirmMessage(pendingCount))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            Toggle(isOn: allowAutoApplyBinding) {
                Text(L10n.AI.Actions.allowWithoutApproval)
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
            .help(L10n.AI.Actions.allowWithoutApprovalHelp)

            HStack(spacing: 8) {
                Button(L10n.Action.cancel) {
                    // 用户明确取消确认：记为已尝试，避免切回 AI 面板后又自动弹。
                    awaitingConfirmation = false
                    chat.markActionApplyAttempted(for: messageID)
                }
                .controlSize(.small)

                Button(L10n.AI.Actions.confirmProceed) {
                    awaitingConfirmation = false
                    performApply()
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

    private func inlineFileOpConfirmationCard(
        _ confirm: AIChatController.InlineFileOpConfirmation
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.AI.Actions.overwriteTitle)
                        .font(.system(size: 12, weight: .semibold))
                    Text(L10n.AI.Actions.overwriteMessage(confirm.fileName))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            Toggle(isOn: allowFileOpsWithoutApprovalBinding) {
                Text(L10n.AI.Actions.allowFileOpsWithoutApproval)
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
            .help(L10n.AI.Actions.allowFileOpsWithoutApprovalHelp)

            HStack(spacing: 8) {
                Button(L10n.Action.cancel) {
                    chat.resolveFileOpConfirmation(false)
                }
                .controlSize(.small)

                Button(L10n.AI.Actions.overwriteConfirm) {
                    // 若用户刚勾选「无批准文件操作」，直接放行后续同类操作。
                    chat.resolveFileOpConfirmation(true)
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

    private func requestApply() {
        guard pendingCount > 0 else { return }
        if chat.requireActionApproval {
            awaitingConfirmation = true
            return
        }
        performApply()
    }

    private func performApply() {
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
                chat: chat,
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

    /// - Parameter userInitiated: 用户刚打开「允许自动应用」时为 true，跳过「仅限刚流式完成」限制。
    private func autoApplyIfAllowed(userInitiated: Bool) {
        guard !chat.requireActionApproval else { return }
        guard pendingCount > 0 else { return }
        guard !isApplying else { return }
        if userInitiated {
            // 用户明确打开自动应用：对本条仍 pending 的建议立刻执行。
        } else {
            // 静默自动应用：仅本进程刚流式完成、且尚未尝试过的消息。
            guard chat.isEligibleForAutoApply(messageID: messageID) else { return }
        }
        awaitingConfirmation = false
        performApply()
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
