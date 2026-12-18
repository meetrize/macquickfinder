import AppKit
import SwiftUI

/// 挂在助手气泡下的本机执行回执（分色卡片，非「你」气泡）。
struct AILocalActionResultView: View {
    let message: AIChatMessage
    var cwd: String = ""
    var selectedPaths: [String] = []
    var showsContinueButton: Bool = true
    var ownerLayoutID: UUID? = nil

    @EnvironmentObject private var chat: AIChatController
    @ObservedObject private var jobStore = JobStore.shared

    private var parsed: AILocalActionResultParser.Parsed {
        AILocalActionResultParser.parse(
            content: message.content,
            messageStatus: message.localActionStatus
        )
    }

    private var status: AILocalActionStatus {
        message.localActionStatus ?? .ok
    }

    var body: some View {
        let result = parsed
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(headerStatusColor(result))
                Text(L10n.AI.Actions.localResultTitle)
                    .font(.system(size: 11, weight: .semibold))
                statusBadge(
                    text: headerStatusLabel(result),
                    color: headerStatusColor(result)
                )
                Spacer(minLength: 0)
            }

            if result.blocks.isEmpty {
                Text(message.content)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            } else {
                ForEach(result.blocks) { block in
                    blockCard(block)
                }
            }

            if let continueKind = manualContinueKind(for: result) {
                continueFooter(
                    kind: continueKind,
                    hint: continueKind == .repair
                        ? result.attentionReasons.first.map(L10n.AI.Actions.localAttentionHint)
                        : nil,
                    tint: continueKind == .repair ? .orange : .accentColor,
                    showsButton: shouldShowManualContinueButton(for: result)
                )
            } else if shouldShowAutoContinueProgress(for: result) {
                Text(L10n.AI.Actions.localAutoRetryProgress(
                    chat.previewVerifyAutoRound,
                    AIChatController.maxPreviewVerifyAutoRounds
                ))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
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
                .strokeBorder(headerStatusColor(result).opacity(0.35), lineWidth: 1)
        )
    }

    /// 本条是否仍需要某种跟进（修复 / 解读 / 推进工作流）。
    private func manualContinueKind(
        for result: AILocalActionResultParser.Parsed
    ) -> AIChatController.LocalActionContinueKind? {
        guard showsContinueButton else { return nil }
        if result.needsAIIntervention { return .repair }
        if result.needsObservationSynthesis { return .synthesize }
        if result.needsWorkflowContinue { return .advance }
        return nil
    }

    /// 自动续跑进行中：只显示进度，不抢手动按钮。
    private func shouldShowAutoContinueProgress(
        for result: AILocalActionResultParser.Parsed
    ) -> Bool {
        guard showsContinueButton else { return false }
        guard manualContinueKind(for: result) != nil else { return false }
        guard chat.isLocalActionAutoContinueInFlight else { return false }
        // 其后已有可见回复，说明流程已接上，不必再刷进度。
        return !hasVisibleFollowUpAfterThisMessage
    }

    /// 仅在「对话卡住、需要用户接手」时显示「继续」。
    private func shouldShowManualContinueButton(
        for result: AILocalActionResultParser.Parsed
    ) -> Bool {
        guard showsContinueButton else { return false }
        guard manualContinueKind(for: result) != nil else { return false }
        guard !chat.isStreaming else { return false }
        // 自动还在跑：交给自动，不出现手动按钮。
        if chat.isLocalActionAutoContinueInFlight { return false }
        // 后面已经接上助手/本机消息：流程未断，隐藏。
        if hasVisibleFollowUpAfterThisMessage { return false }
        // 自动用尽，或从未自动且本条仍是末尾 → 需要用户点「继续」。
        return true
    }

    /// 本条 localAction 之后是否已有可见的助手/本机消息（表示对话已续上）。
    private var hasVisibleFollowUpAfterThisMessage: Bool {
        let messages = chat.activeMessages
        guard let idx = messages.firstIndex(where: { $0.id == message.id }) else {
            return false
        }
        return messages[(idx + 1)...].contains { later in
            if later.hiddenFromUI == true { return false }
            return later.role == .assistant || later.role == .localAction
        }
    }

    @ViewBuilder
    private func continueFooter(
        kind: AIChatController.LocalActionContinueKind,
        hint: String?,
        tint: Color,
        showsButton: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let hint, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if chat.didExhaustPreviewVerifyAutoRounds {
                Text(L10n.AI.Actions.localAutoRetryExhausted(
                    AIChatController.maxPreviewVerifyAutoRounds
                ))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }
            if showsButton {
                Button(L10n.AI.Actions.askAIContinue) {
                    chat.continueFromLocalActionResult(
                        message,
                        cwd: cwd,
                        selectedPaths: selectedPaths,
                        isAutomatic: false,
                        kind: kind
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(tint)
                .help(continueButtonHelp(for: kind))
            }
        }
    }

    private func continueButtonHelp(for kind: AIChatController.LocalActionContinueKind) -> String {
        switch kind {
        case .repair:
            return L10n.AI.Actions.askAIContinueHelpRepair
        case .synthesize:
            return L10n.AI.Actions.askAIContinueHelpSynthesize
        case .advance:
            return L10n.AI.Actions.askAIContinueHelpAdvance
        }
    }

    // MARK: - Block cards

    @ViewBuilder
    private func blockCard(_ block: AILocalActionResultParser.Block) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: iconName(for: block.kind))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accentColor(for: block.kind))
                Text(kindTitle(block.kind))
                    .font(.system(size: 11, weight: .semibold))
                statusBadge(text: outcomeLabel(block.outcome), color: outcomeColor(block.outcome))
                Spacer(minLength: 0)
            }

            switch block.kind {
            case .write:
                writeBody(block)
            case .shell:
                shellBody(block)
            case .open:
                openBody(block)
            case .other:
                Text(block.output)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(accentColor(for: block.kind).opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(accentColor(for: block.kind).opacity(0.45), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func writeBody(_ block: AILocalActionResultParser.Block) -> some View {
        if let path = block.path, !path.isEmpty {
            clickablePath(path)
        }
        if let bytes = block.byteCount {
            Text(L10n.AI.Actions.bytesLabel(bytes))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func shellBody(_ block: AILocalActionResultParser.Block) -> some View {
        if let command = block.command, !command.isEmpty {
            shellCommandBlock(command)
        }

        let liveJob = block.jobID.flatMap { jobStore.job(id: $0) }
        HStack(spacing: 8) {
            if let liveJob, liveJob.isActive {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed: String = {
                        guard let started = liveJob.startedAt else { return "—" }
                        let total = max(0, Int(context.date.timeIntervalSince(started)))
                        let m = total / 60
                        let s = total % 60
                        return m > 0 ? String(format: "%d:%02d", m, s) : "\(s)s"
                    }()
                    Text(L10n.AI.Processes.runningElapsed(elapsed))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                }
            } else if let liveJob, let code = liveJob.exitCode {
                Text(L10n.AI.Actions.localShellExit(Int(code)))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(code == 0 ? Color.secondary : Color.red)
            } else if block.stillRunning {
                Text(L10n.AI.Actions.localShellStillRunning)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
            } else if let code = block.exitCode {
                Text(L10n.AI.Actions.localShellExit(code))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(code == 0 ? Color.secondary : Color.red)
            }
            Spacer(minLength: 0)
            if let jobID = block.jobID {
                if liveJob?.isActive == true {
                    Button(L10n.AI.Processes.terminate) {
                        JobStore.shared.cancel(jobID: jobID)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.red)
                }
                Button(L10n.AI.Processes.showInManager) {
                    var info: [AnyHashable: Any] = ["highlightJobID": jobID]
                    if let ownerLayoutID {
                        info["ownerLayoutID"] = ownerLayoutID
                    }
                    NotificationCenter.default.post(
                        name: .aiProcessManagerOpen,
                        object: nil,
                        userInfo: info
                    )
                }
                .buttonStyle(.borderless)
                .font(.system(size: 10))
            }
        }

        if let reason = block.attentionReason {
            Text(reason)
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }

        if !block.output.isEmpty {
            ShellOutputDisclosure(
                output: block.output,
                initiallyExpanded: block.outcome == .failed || block.outcome == .needsAttention
            )
        }
    }

    @ViewBuilder
    private func openBody(_ block: AILocalActionResultParser.Block) -> some View {
        if let url = block.url, !url.isEmpty {
            clickableURL(url)
        }
        if let title = block.pageTitle, !title.isEmpty {
            Text(L10n.AI.Actions.localOpenTitle(title))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        if let openStatus = block.openStatus, !openStatus.isEmpty {
            Text(openStatus)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        if let pageText = block.pageText, !pageText.isEmpty {
            ShellOutputDisclosure(
                output: pageText,
                initiallyExpanded: block.outcome == .failed || block.outcome == .needsAttention,
                expandLabel: L10n.AI.Actions.localPageExpand
            )
        } else if block.openStatus?.lowercased() == "loaded" {
            Text(L10n.AI.Actions.localPageUnavailable)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func shellCommandBlock(_ command: String) -> some View {
        let shown = AILocalActionWireCompactor.truncate(
            command,
            max: AILocalActionWireCompactor.maxCommandChars
        )
        return HStack(alignment: .top, spacing: 6) {
            Text("$")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.purple.opacity(0.8))
            Text(shown)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10))
            }
            .buttonStyle(.borderless)
            .help(L10n.AI.Actions.localCopyCommand)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private func clickablePath(_ path: String) -> some View {
        Button {
            openPath(path)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "doc")
                    .font(.system(size: 10))
                Text(path)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .help(L10n.AI.Actions.localOpenPathHelp)
    }

    private func clickableURL(_ urlString: String) -> some View {
        Button {
            openWebOrFileURL(urlString)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "link")
                    .font(.system(size: 10))
                Text(urlString)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .help(L10n.AI.Actions.localOpenURLHelp)
    }

    private func statusBadge(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(color.opacity(0.15))
            )
    }

    // MARK: - Actions

    private func openPath(_ raw: String) {
        let resolved: String
        if raw.hasPrefix("/") {
            resolved = (raw as NSString).standardizingPath
        } else if !cwd.isEmpty {
            resolved = ((cwd as NSString).appendingPathComponent(raw) as NSString).standardizingPath
        } else {
            resolved = raw
        }
        if FileManager.default.fileExists(atPath: resolved) {
            FinderHelper.reveal(at: resolved)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(resolved, forType: .string)
        }
    }

    private func openWebOrFileURL(_ raw: String) {
        if let url = AIURLPreviewController.parseUserEnteredURL(raw),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            Task { @MainActor in
                _ = await AIURLPreviewController.shared.presentAndLoad(url, timeout: 15)
            }
            return
        }
        if let url = URL(string: raw), NSWorkspace.shared.open(url) {
            return
        }
        openPath(raw)
    }

    // MARK: - Labels / colors

    private func accentColor(for kind: AILocalActionResultParser.BlockKind) -> Color {
        switch kind {
        case .write: return .blue
        case .shell: return .purple
        case .open: return .teal
        case .other: return .secondary
        }
    }

    private func iconName(for kind: AILocalActionResultParser.BlockKind) -> String {
        switch kind {
        case .write: return "doc.badge.plus"
        case .shell: return "terminal"
        case .open: return "safari"
        case .other: return "square.stack.3d.up"
        }
    }

    private func kindTitle(_ kind: AILocalActionResultParser.BlockKind) -> String {
        switch kind {
        case .write: return L10n.AI.Actions.localKindWrite
        case .shell: return L10n.AI.Actions.localKindShell
        case .open: return L10n.AI.Actions.localKindOpen
        case .other: return L10n.AI.Actions.localKindOther
        }
    }

    private func outcomeLabel(_ outcome: AILocalActionResultParser.BlockOutcome) -> String {
        switch outcome {
        case .ok: return L10n.AI.Actions.localStatusOK
        case .failed: return L10n.AI.Actions.localStatusFailed
        case .skipped: return L10n.AI.Actions.localStatusSkipped
        case .needsAttention: return L10n.AI.Actions.localStatusNeedsAttention
        case .unknown: return L10n.AI.Actions.localStatusUnknown
        }
    }

    private func outcomeColor(_ outcome: AILocalActionResultParser.BlockOutcome) -> Color {
        switch outcome {
        case .ok: return .green
        case .failed: return .red
        case .skipped: return .secondary
        case .needsAttention: return .orange
        case .unknown: return .secondary
        }
    }

    private func headerStatusColor(_ result: AILocalActionResultParser.Parsed) -> Color {
        if result.needsAIIntervention { return .orange }
        return outcomeColor(status == .ok ? .ok : mapMessageStatus(status))
    }

    private func headerStatusLabel(_ result: AILocalActionResultParser.Parsed) -> String {
        if result.blocks.contains(where: { $0.outcome == .needsAttention }) {
            return L10n.AI.Actions.localStatusNeedsAttention
        }
        switch status {
        case .ok: return L10n.AI.Actions.localStatusOK
        case .failed: return L10n.AI.Actions.localStatusFailed
        case .skipped: return L10n.AI.Actions.localStatusSkipped
        case .mixed: return L10n.AI.Actions.localStatusMixed
        }
    }

    private func mapMessageStatus(_ status: AILocalActionStatus) -> AILocalActionResultParser.BlockOutcome {
        switch status {
        case .ok: return .ok
        case .failed: return .failed
        case .skipped: return .skipped
        case .mixed: return .needsAttention
        }
    }
}

private struct ShellOutputDisclosure: View {
    let output: String
    var initiallyExpanded: Bool
    var expandLabel: String

    @State private var isExpanded: Bool

    init(
        output: String,
        initiallyExpanded: Bool,
        expandLabel: String = L10n.AI.Actions.localOutputExpand
    ) {
        self.output = output
        self.initiallyExpanded = initiallyExpanded
        self.expandLabel = expandLabel
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(isExpanded
                           ? L10n.AI.Actions.localResultCollapse
                           : expandLabel)
                        .font(.system(size: 10))
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            if isExpanded {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(output)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }
        }
    }
}
