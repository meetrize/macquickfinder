import SwiftUI

extension Notification.Name {
    /// 打开 AI 进程管理 Sheet；userInfo: highlightJobID (UUID)、ownerLayoutID (UUID)。
    static let aiProcessManagerOpen = Notification.Name("aiProcessManagerOpen")
}

/// AI 创建进程的中心管理面：归属提示词、单条/批量结束、跳转输出。
struct AIProcessManagerView: View {
    let ownerLayoutID: UUID
    var initialHighlightJobID: UUID? = nil
    var onDismiss: () -> Void
    var onJumpToMessage: (UUID /* session */, UUID /* message */) -> Void

    @ObservedObject private var jobStore = JobStore.shared
    @State private var scopeThisWindowOnly = true
    @State private var showFinished = false
    @State private var highlightJobID: UUID?

    private var filteredJobs: [JobRecord] {
        let owner = scopeThisWindowOnly ? ownerLayoutID : nil
        return jobStore.aiJobs(ownerLayoutID: owner, activeOnly: false)
            .sorted { lhs, rhs in
                if lhs.isActive != rhs.isActive { return lhs.isActive && !rhs.isActive }
                let l = lhs.startedAt ?? .distantPast
                let r = rhs.startedAt ?? .distantPast
                return l > r
            }
    }

    private var activeJobs: [JobRecord] { filteredJobs.filter(\.isActive) }
    private var finishedJobs: [JobRecord] { filteredJobs.filter { !$0.isActive } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if filteredJobs.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(activeJobs) { job in
                            jobRow(job)
                        }
                        if !finishedJobs.isEmpty {
                            DisclosureGroup(isExpanded: $showFinished) {
                                ForEach(finishedJobs) { job in
                                    jobRow(job)
                                }
                            } label: {
                                Text(L10n.AI.Processes.finishedSection(finishedJobs.count))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(minWidth: 420, idealWidth: 480, minHeight: 320, idealHeight: 420)
        .onAppear {
            highlightJobID = initialHighlightJobID
            if let highlightJobID, let job = jobStore.job(id: highlightJobID), !job.isActive {
                showFinished = true
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(L10n.AI.Processes.title)
                .font(.headline)
            Spacer(minLength: 0)
            Picker("", selection: $scopeThisWindowOnly) {
                Text(L10n.AI.Processes.scopeThisWindow).tag(true)
                Text(L10n.AI.Processes.scopeAllWindows).tag(false)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            Button(L10n.AI.Processes.terminateAll) {
                terminateAllVisible()
            }
            .disabled(activeJobs.isEmpty)
            Button(L10n.Action.ok) { onDismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(L10n.AI.Processes.empty)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func jobRow(_ job: JobRecord) -> some View {
        let highlighted = highlightJobID == job.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(job.isActive ? Color.orange : Color.secondary.opacity(0.45))
                    .frame(width: 7, height: 7)
                Text(statusLine(for: job))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(job.isActive ? Color.orange : Color.secondary)
                Spacer(minLength: 0)
            }

            Text(job.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)

            if let excerpt = job.provenance?.userPromptExcerpt, !excerpt.isEmpty {
                Button {
                    jumpToPrompt(for: job)
                } label: {
                    Text(L10n.AI.Processes.fromPrompt(excerpt))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .help(L10n.AI.Processes.jumpToPromptHelp)
            }

            Text(job.displayCommand)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                if let pid = job.recordedProcessID ?? job.process?.processIdentifier, pid > 0 {
                    Text(L10n.AI.Processes.pid(Int(pid)))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if job.provenance?.detachRisk == true {
                    Text(L10n.AI.Processes.detachWarning)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
                Button(L10n.AI.Processes.viewOutput) {
                    revealOutput(jobID: job.id)
                }
                .buttonStyle(.borderless)
                if job.isActive {
                    Button(L10n.AI.Processes.terminate) {
                        terminate(job)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(highlighted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    highlighted ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
        )
    }

    private func statusLine(for job: JobRecord) -> String {
        if job.isActive {
            let elapsed: String
            if let started = job.startedAt {
                elapsed = formatDuration(Date().timeIntervalSince(started))
            } else {
                elapsed = "—"
            }
            return L10n.AI.Processes.runningElapsed(elapsed)
        }
        if job.status == .cancelled {
            return L10n.AI.Processes.statusCancelled
        }
        if let code = job.exitCode {
            return L10n.AI.Processes.statusExit(Int(code))
        }
        return job.status.rawValue
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let m = total / 60
        let s = total % 60
        if m > 0 {
            return String(format: "%d:%02d", m, s)
        }
        return "\(s)s"
    }

    private func terminate(_ job: JobRecord) {
        let hadDetachRisk = job.provenance?.detachRisk == true
        JobStore.shared.cancel(jobID: job.id)
        if hadDetachRisk {
            let alert = NSAlert()
            alert.messageText = L10n.AI.Processes.detachAfterTerminateTitle
            alert.informativeText = L10n.AI.Processes.detachAfterTerminateMessage
            alert.alertStyle = .informational
            alert.addButton(withTitle: L10n.Action.ok)
            alert.runModal()
        }
    }

    private func terminateAllVisible() {
        let owner = scopeThisWindowOnly ? ownerLayoutID : nil
        _ = JobStore.shared.cancelAIJobs(ownerLayoutID: owner)
    }

    private func revealOutput(jobID: UUID) {
        JobStore.shared.selectedJobID = jobID
        if let layout = ActiveWindowLayoutCenter.shared.resolveLayoutForOutputPanel() {
            ActiveWindowLayoutCenter.shared.showOutputPanel(on: layout)
        }
    }

    private func jumpToPrompt(for job: JobRecord) {
        guard let sessionID = job.provenance?.sessionID,
              let messageID = job.provenance?.userMessageID else { return }
        onJumpToMessage(sessionID, messageID)
        onDismiss()
    }
}
