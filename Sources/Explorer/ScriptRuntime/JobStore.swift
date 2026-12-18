import AppKit
import Combine
import Foundation

@MainActor
final class JobStore: ObservableObject {
    static let shared = JobStore()

    @Published private(set) var jobs: [JobRecord] = []
    @Published var selectedJobID: UUID?

    private var settings: SnippetsSettings { SnippetsSettings.shared }
    private let maxStoredJobs = 50
    private var pendingShellRuns: [PendingShellRun] = []
    private var pendingOutputPublishes: [UUID: JobRecord] = [:]
    private var outputPublishScheduled = false
    private var stderrStreamStates: [UUID: StreamProgressOutput.StreamState] = [:]
    private var archiveCompletionHandlers: [UUID: (JobStatus, JobRecord?) -> Void] = [:]
    private var gitCompletionHandlers: [UUID: (JobStatus, JobRecord?) -> Void] = [:]
    /// 通用 Job 结束回调（AI shell 等待结果等）。
    private var jobCompletionHandlers: [UUID: (JobStatus, JobRecord?) -> Void] = [:]

    private struct PendingShellRun {
        var jobID: UUID
        var snippet: Snippet
        var expandedContent: String
        var workingDirectory: String?
    }

    private init() {}

    var selectedJob: JobRecord? {
        guard let id = selectedJobID else { return jobs.last }
        return jobs.first { $0.id == id } ?? jobs.last
    }

    /// 输出面板可见但尚无 Job 时，创建空闲 Shell Tab，使面板呈现命令框与空输出区。
    @discardableResult
    func ensureShellSessionIfNeeded() -> UUID? {
        guard jobs.isEmpty else { return selectedJobID }
        let shell = SnippetDefaults.inPlaceShellSnippet
        let jobID = createJob(
            snippetName: shell.name,
            displayCommand: "",
            source: .shellSession,
            expandedContent: "",
            workingDirectory: nil
        )
        if let idx = jobs.firstIndex(where: { $0.id == jobID }) {
            jobs[idx].status = .succeeded
        }
        return jobID
    }

    @discardableResult
    func createJob(
        snippetName: String,
        displayCommand: String,
        source: JobSource,
        expandedContent: String? = nil,
        workingDirectory: String? = nil,
        provenance: AIJobProvenance? = nil
    ) -> UUID {
        let job = JobRecord(
            id: UUID(),
            snippetName: snippetName,
            displayCommand: displayCommand,
            expandedContent: expandedContent ?? displayCommand,
            workingDirectory: workingDirectory,
            source: source,
            status: .queued,
            stdout: "",
            stderr: "",
            outputTruncated: false,
            exitCode: nil,
            startedAt: nil,
            endedAt: nil,
            process: nil,
            provenance: provenance,
            recordedProcessID: nil
        )
        jobs.append(job)
        selectedJobID = job.id
        trimOldJobs()
        return job.id
    }

    /// AI 创建的 Job；`ownerLayoutID == nil` 表示全部窗口。
    func aiJobs(ownerLayoutID: UUID? = nil, activeOnly: Bool = false) -> [JobRecord] {
        jobs.filter { job in
            guard job.isAIAction else { return false }
            if let ownerLayoutID {
                guard job.provenance?.ownerLayoutID == ownerLayoutID else { return false }
            }
            if activeOnly {
                return job.isActive
            }
            return true
        }
    }

    func runningAIJobs(ownerLayoutID: UUID? = nil) -> [JobRecord] {
        aiJobs(ownerLayoutID: ownerLayoutID, activeOnly: true)
    }

    var activeAIJobCount: Int {
        runningAIJobs().count
    }

    func activeAIJobCount(ownerLayoutID: UUID) -> Int {
        runningAIJobs(ownerLayoutID: ownerLayoutID).count
    }

    /// 仅结束 AI Job（不碰 Snippet / Git / 手工 Shell）。
    @discardableResult
    func cancelAIJobs(ownerLayoutID: UUID? = nil) -> Int {
        let ids = runningAIJobs(ownerLayoutID: ownerLayoutID).map(\.id)
        for id in ids {
            cancel(jobID: id)
        }
        return ids.count
    }

    func job(id: UUID) -> JobRecord? {
        jobs.first { $0.id == id }
    }

    /// 关闭输出面板时：只清已结束 Job，保留仍在运行的（尤其是 AI 长任务）。
    func clearFinishedJobsKeepingRunning() {
        pendingShellRuns.removeAll { pending in
            guard let job = jobs.first(where: { $0.id == pending.jobID }) else { return true }
            return !job.isActive
        }
        jobs.removeAll { !$0.isActive }
        if let selectedJobID, jobs.contains(where: { $0.id == selectedJobID }) {
            return
        }
        selectedJobID = jobs.last?.id
    }

    func appendOutput(jobID: UUID, stdout: String? = nil, stderr: String? = nil) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        var job = pendingOutputPublishes[jobID] ?? jobs[idx]
        let wasTruncated = job.outputTruncated

        if let stdout, !stdout.isEmpty {
            _ = OutputStreamLimiter.append(
                stdout: &job.stdout,
                stderr: &job.stderr,
                truncated: &job.outputTruncated,
                stdoutChunk: stdout,
                stderrChunk: nil,
                truncationNotice: L10n.Snippets.Output.truncated
            )
        }
        if let stderr, !stderr.isEmpty {
            appendStderrStream(jobID: jobID, job: &job, chunk: stderr, truncationNotice: L10n.Snippets.Output.truncated)
        }

        if job.status == .running {
            OutputRunningDisplayBuffer.trimPreservingTail(&job.stdout)
            pendingOutputPublishes[jobID] = job
            if job.outputTruncated, !wasTruncated {
                publishOutputNow(jobID: jobID, job: job)
                pendingOutputPublishes.removeValue(forKey: jobID)
            } else {
                scheduleRunningOutputPublish()
            }
        } else {
            publishOutputNow(jobID: jobID, job: job)
        }

        if !wasTruncated, job.outputTruncated {
            terminateProcess(for: jobID)
        }
    }

    private func publishOutputNow(jobID: UUID, job: JobRecord) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[idx].stdout = job.stdout
        jobs[idx].stderr = job.stderr
        jobs[idx].outputTruncated = job.outputTruncated
    }

    private func scheduleRunningOutputPublish() {
        guard !outputPublishScheduled else { return }
        outputPublishScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            self.outputPublishScheduled = false
            self.flushPendingOutputPublishes()
        }
    }

    private func flushPendingOutputPublishes() {
        let pending = pendingOutputPublishes
        pendingOutputPublishes.removeAll()
        for (jobID, job) in pending {
            publishOutputNow(jobID: jobID, job: job)
        }
    }

    private func flushPendingOutput(for jobID: UUID) {
        guard let job = pendingOutputPublishes.removeValue(forKey: jobID) else { return }
        publishOutputNow(jobID: jobID, job: job)
    }

    func markRunning(jobID: UUID, process: Process) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[idx].status = .running
        jobs[idx].process = process
        jobs[idx].startedAt = Date()
        let pid = process.processIdentifier
        if pid > 0 {
            jobs[idx].recordedProcessID = pid
        }
    }

    func markFinished(jobID: UUID, exitCode: Int32) {
        flushPendingOutput(for: jobID)
        flushStderrStreamTail(jobID: jobID)
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        if jobs[idx].status == .cancelled {
            return
        }
        JobOutputSanitizer.stripEmbeddedScriptEcho(
            from: &jobs[idx].stdout,
            scriptBody: jobs[idx].expandedContent
        )
        jobs[idx].stderr = ""
        jobs[idx].exitCode = exitCode
        jobs[idx].endedAt = Date()
        jobs[idx].process = nil
        jobs[idx].status = exitCode == 0 ? .succeeded : .failed
        OutputSessionFormatting.attachCompletionStatus(to: &jobs[idx].stdout, exitCode: exitCode)
        dispatchArchiveCompletion(jobID: jobID, status: jobs[idx].status)
        dispatchGitCompletion(jobID: jobID, status: jobs[idx].status)
        dispatchJobCompletion(jobID: jobID, status: jobs[idx].status)
        GitWorkingTreeRefreshCenter.notifyIfShellJobMutatedWorkingTree(
            job: jobs[idx],
            status: jobs[idx].status
        )
        pumpQueue()
    }

    func markFailed(jobID: UUID, message: String) {
        flushPendingOutput(for: jobID)
        flushStderrStreamTail(jobID: jobID)
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        appendOutput(jobID: jobID, stderr: message)
        OutputSessionFormatting.attachCompletionStatus(to: &jobs[idx].stdout, exitCode: 1)
        jobs[idx].endedAt = Date()
        jobs[idx].process = nil
        jobs[idx].status = .failed
        jobs[idx].exitCode = 1
        dispatchArchiveCompletion(jobID: jobID, status: .failed)
        dispatchGitCompletion(jobID: jobID, status: .failed)
        dispatchJobCompletion(jobID: jobID, status: .failed)
        pumpQueue()
    }

    func cancel(jobID: UUID) {
        pendingShellRuns.removeAll { $0.jobID == jobID }
        flushPendingOutput(for: jobID)
        flushStderrStreamTail(jobID: jobID)
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        if jobs[idx].status == .running {
            if let process = jobs[idx].process {
                JobProcessTermination.terminate(process)
            }
        }
        jobs[idx].process = nil
        jobs[idx].status = .cancelled
        jobs[idx].endedAt = Date()
        OutputSessionFormatting.attachCancelledStatus(to: &jobs[idx].stdout)
        dispatchArchiveCompletion(jobID: jobID, status: .cancelled)
        dispatchGitCompletion(jobID: jobID, status: .cancelled)
        dispatchJobCompletion(jobID: jobID, status: .cancelled)
        pumpQueue()
    }

    /// 关闭终端/输出面板时：终止所有运行中进程并清空 Job（不负责改 dock 布局）。
    func terminateAndClearAllJobs() {
        pendingShellRuns.removeAll()
        for job in jobs where job.status == .running {
            if let process = job.process {
                JobProcessTermination.terminate(process)
            }
            dispatchArchiveCompletion(jobID: job.id, status: .cancelled)
            dispatchGitCompletion(jobID: job.id, status: .cancelled)
            dispatchJobCompletion(jobID: job.id, status: .cancelled)
        }
        jobs.removeAll()
        selectedJobID = nil
    }

    /// 注册 Job 结束回调（终态只触发一次）。若 Job 已结束则立即回调。
    func registerCompletionHandler(
        jobID: UUID,
        completion: @escaping (JobStatus, JobRecord?) -> Void
    ) {
        if let job = jobs.first(where: { $0.id == jobID }),
           job.status == .succeeded || job.status == .failed || job.status == .cancelled {
            completion(job.status, job)
            return
        }
        jobCompletionHandlers[jobID] = completion
    }

    /// 等待 Job 进入终态；`timeout` 到期仍在 running/queued 时返回当前快照（便于后台长驻进程继续链式 open）。
    func waitUntilFinished(
        jobID: UUID,
        timeout: TimeInterval? = nil
    ) async -> (JobStatus, JobRecord?) {
        if let job = jobs.first(where: { $0.id == jobID }),
           job.status == .succeeded || job.status == .failed || job.status == .cancelled {
            return (job.status, job)
        }

        return await withCheckedContinuation { continuation in
            var resumed = false
            var timeoutTask: Task<Void, Never>?
            let resumeOnce: (JobStatus, JobRecord?) -> Void = { status, job in
                guard !resumed else { return }
                resumed = true
                timeoutTask?.cancel()
                continuation.resume(returning: (status, job))
            }

            registerCompletionHandler(jobID: jobID) { status, job in
                resumeOnce(status, job)
            }

            if let timeout, timeout > 0 {
                timeoutTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    let job = self.jobs.first { $0.id == jobID }
                    let status = job?.status ?? .running
                    if status == .running || status == .queued {
                        // 超时仍在跑：视为「已启动」交给调用方，不摘掉真正的 completion（若稍后结束可忽略）。
                        self.jobCompletionHandlers.removeValue(forKey: jobID)
                        resumeOnce(status, job)
                    }
                }
            }
        }
    }

    private func dispatchJobCompletion(jobID: UUID, status: JobStatus) {
        guard let handler = jobCompletionHandlers.removeValue(forKey: jobID) else { return }
        let job = jobs.first { $0.id == jobID }
        handler(status, job)
    }

    func removeJob(id: UUID) {
        cancel(jobID: id)
        jobs.removeAll { $0.id == id }
        if selectedJobID == id {
            selectedJobID = jobs.last?.id
        }
        if jobs.isEmpty {
            closeOutputPanel(clearJobs: false)
        }
    }

    /// 关闭除指定 Job 外的所有 Job。
    func removeOtherJobs(keeping keptJobID: UUID) {
        let idsToRemove = jobs.map(\.id).filter { $0 != keptJobID }
        guard !idsToRemove.isEmpty else { return }
        for id in idsToRemove {
            cancel(jobID: id)
        }
        jobs.removeAll { $0.id != keptJobID }
        selectedJobID = keptJobID
    }

    /// 关闭全部 Job（不隐藏输出面板）。
    func removeAllJobs() {
        terminateAndClearAllJobs()
        closeOutputPanel(clearJobs: false)
    }

    /// 关闭输出面板。
    /// - `clearJobs`：清空并终止全部 Job（含运行中）。
    /// - `keepRunningJobs`：仅清理已结束 Job，保留运行中进程（与关窗「保持运行」一致）。
    func closeOutputPanel(clearJobs: Bool = true, keepRunningJobs: Bool = false) {
        if keepRunningJobs {
            clearFinishedJobsKeepingRunning()
        } else if clearJobs {
            terminateAndClearAllJobs()
        } else {
            pendingShellRuns.removeAll()
        }
        if let layout = ActiveWindowLayoutCenter.shared.keyWindowLayout {
            ActiveWindowLayoutCenter.shared.hideOutputPanel(on: layout)
        } else {
            ActiveWindowLayoutCenter.shared.hideOutputPanelOnAllWindows()
        }
    }

    /// 关 Output 标签前：若有运行中 Job，询问用户如何处理。
    /// - Returns: `true` 表示可以继续关闭面板。
    @discardableResult
    func confirmCloseOutputPanelIfNeeded() -> Bool {
        let running = jobs.filter(\.isActive)
        guard !running.isEmpty else {
            terminateAndClearAllJobs()
            return true
        }
        let alert = NSAlert()
        alert.messageText = L10n.AI.Processes.outputCloseTitle
        alert.informativeText = L10n.AI.Processes.outputCloseMessage(running.count)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.AI.Processes.outputCloseTerminate)
        alert.addButton(withTitle: L10n.AI.Processes.outputCloseKeep)
        alert.addButton(withTitle: L10n.Action.cancel)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            terminateAndClearAllJobs()
            return true
        case .alertSecondButtonReturn:
            clearFinishedJobsKeepingRunning()
            return true
        default:
            return false
        }
    }

    func clearOutput(jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[idx].stdout = ""
        jobs[idx].stderr = ""
        jobs[idx].outputTruncated = false
    }

    func rerunEditedCommand(
        fromJobID: UUID,
        content: String,
        context: OutputExecutionContext,
        previousDirectory: String? = nil,
        onDirectoryChange: ((String) -> Void)? = nil
    ) {
        SnippetExecutionService.rerunEditedCommand(
            fromJobID: fromJobID,
            content: content,
            context: context,
            jobStore: self,
            previousDirectory: previousDirectory,
            onDirectoryChange: onDirectoryChange
        )
    }

    func executeInPlace(
        jobID: UUID,
        rawCommand: String,
        context: OutputExecutionContext,
        settings: SnippetsSettings? = nil,
        previousDirectory: String? = nil,
        onDirectoryChange: ((String) -> Void)? = nil
    ) {
        let settings = settings ?? SnippetsSettings.shared
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }

        let trimmed = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let status = jobs[index].status
        guard status != .running else { return }

        if trimmed == "clear" {
            applyClearCommand(jobID: jobID, index: index, cwd: SnippetExpander.standardize(context.cwd))
            return
        }

        inlinePendingStderr(jobID: jobID)

        let snippet = SnippetExecutionService.resolveShellSnippet(for: jobs[index])
        let cwd = SnippetExpander.standardize(context.cwd)

        do {
            let expanded = try SnippetExpander.expand(
                trimmed,
                context: context.snippetContext,
                scriptType: .shell
            )

            if let onDirectoryChange,
               let newDirectory = OutputDirectoryChangeParser.resolveLeadingDirectoryChange(
                expandedCommand: expanded,
                currentDirectory: cwd,
                previousDirectory: previousDirectory
               ) {
                onDirectoryChange(newDirectory)
            }

            appendOutput(
                jobID: jobID,
                stdout: OutputSessionFormatting.prompt(cwd: cwd, command: trimmed)
            )

            jobs[index].expandedContent = trimmed
            jobs[index].displayCommand = trimmed
            jobs[index].workingDirectory = cwd
            jobs[index].status = .queued
            jobs[index].exitCode = nil
            jobs[index].endedAt = nil
            jobs[index].startedAt = nil
            jobs[index].process = nil

            if settings.autoShowOutputPanelOnShellRun {
                OutputPanelPresenter.showIfAutoEnabled()
            }

            scheduleShellRun(
                snippet: snippet,
                expandedContent: expanded,
                jobID: jobID,
                workingDirectory: cwd
            )
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            appendOutput(
                jobID: jobID,
                stdout: OutputSessionFormatting.prompt(cwd: cwd, command: trimmed)
            )
            appendOutput(jobID: jobID, stderr: message + "\n")
            OutputSessionFormatting.attachCompletionStatus(to: &jobs[index].stdout, exitCode: 1)
            jobs[index].expandedContent = trimmed
            jobs[index].displayCommand = trimmed
            jobs[index].workingDirectory = cwd
            jobs[index].status = .failed
            jobs[index].exitCode = 1
            jobs[index].endedAt = Date()
            jobs[index].process = nil
        }
    }

    func runningCount() -> Int {
        jobs.filter { $0.status == .running }.count
    }

    @discardableResult
    func runArchiveShellCommand(
        jobTitle: String,
        displayCommand: String,
        shellCommand: String,
        workingDirectory: String?,
        preamble: String? = nil,
        extraEnvironment: [String: String] = [:],
        completion: @escaping (JobStatus, JobRecord?) -> Void
    ) -> UUID {
        // Job 记录只保留无密码明文的命令；密码若有则仅经 process.environment 传递。
        let jobID = createJob(
            snippetName: jobTitle,
            displayCommand: displayCommand,
            source: .archiveOperation,
            expandedContent: shellCommand,
            workingDirectory: workingDirectory
        )
        archiveCompletionHandlers[jobID] = completion

        if let layout = ActiveWindowLayoutCenter.shared.keyWindowLayout {
            ActiveWindowLayoutCenter.shared.showOutputPanel(on: layout)
        }

        if let preamble, !preamble.isEmpty {
            appendOutput(jobID: jobID, stdout: preamble)
        }
        appendOutput(
            jobID: jobID,
            stdout: OutputSessionFormatting.prompt(
                cwd: workingDirectory ?? "",
                command: displayCommand
            )
        )

        let process = Process()
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in extraEnvironment {
            environment[key] = value
        }
        process.environment = environment
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", shellCommand]
        if let workingDirectory, !workingDirectory.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }

        ProcessOutputStreamer.attach(to: process, jobID: jobID)
        do {
            try process.run()
            JobProcessTermination.adoptOwnProcessGroup(process)
            markRunning(jobID: jobID, process: process)
        } catch {
            markFailed(jobID: jobID, message: error.localizedDescription)
        }
        return jobID
    }

    private func dispatchArchiveCompletion(jobID: UUID, status: JobStatus) {
        guard let handler = archiveCompletionHandlers.removeValue(forKey: jobID) else { return }
        let job = jobs.first { $0.id == jobID }
        handler(status, job)
    }

    func runGitCommand(
        jobTitle: String,
        displayCommand: String,
        arguments: [String],
        workingDirectory: String,
        showOutputPanel: Bool,
        layout: ExplorerWindowLayoutState?,
        completion: @escaping (JobStatus, JobRecord?) -> Void
    ) -> UUID {
        let jobID = createJob(
            snippetName: jobTitle,
            displayCommand: displayCommand,
            source: .gitOperation(label: jobTitle),
            expandedContent: displayCommand,
            workingDirectory: workingDirectory
        )
        gitCompletionHandlers[jobID] = completion

        if showOutputPanel {
            OutputPanelPresenter.showIfAutoEnabled(on: layout)
        }

        appendOutput(
            jobID: jobID,
            stdout: OutputSessionFormatting.prompt(
                cwd: workingDirectory,
                command: displayCommand
            )
        )

        let process = Process()
        process.environment = ProcessInfo.processInfo.environment
        process.executableURL = GitCLI.resolveExecutableURL()
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)

        ProcessOutputStreamer.attach(to: process, jobID: jobID)
        do {
            try process.run()
            JobProcessTermination.adoptOwnProcessGroup(process)
            markRunning(jobID: jobID, process: process)
        } catch {
            markFailed(jobID: jobID, message: error.localizedDescription)
        }
        return jobID
    }

    private func dispatchGitCompletion(jobID: UUID, status: JobStatus) {
        guard let handler = gitCompletionHandlers.removeValue(forKey: jobID) else { return }
        let job = jobs.first { $0.id == jobID }
        handler(status, job)
    }

    func scheduleShellRun(
        snippet: Snippet,
        expandedContent: String,
        jobID: UUID,
        workingDirectory: String?
    ) {
        let pending = PendingShellRun(
            jobID: jobID,
            snippet: snippet,
            expandedContent: expandedContent,
            workingDirectory: workingDirectory
        )
        if runningCount() < settings.clampedMaxConcurrentJobs {
            startShellRun(pending)
        } else {
            pendingShellRuns.append(pending)
        }
    }

    private func startShellRun(_ pending: PendingShellRun) {
        ShellRunner.run(
            snippet: pending.snippet,
            expandedContent: pending.expandedContent,
            jobID: pending.jobID,
            workingDirectory: pending.workingDirectory
        )
    }

    private func pumpQueue() {
        while runningCount() < settings.clampedMaxConcurrentJobs, !pendingShellRuns.isEmpty {
            let next = pendingShellRuns.removeFirst()
            startShellRun(next)
        }
    }

    private func trimOldJobs() {
        if jobs.count > maxStoredJobs {
            jobs.removeFirst(jobs.count - maxStoredJobs)
        }
    }

    private func terminateProcess(for jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              let process = jobs[idx].process else { return }
        JobProcessTermination.terminate(process)
    }

    /// 将旧版独立 stderr 缓冲并入 stdout 时间线（避免错误信息堆在后续命令下方）。
    private func inlinePendingStderr(jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        let pending = jobs[idx].stderr
        guard !pending.isEmpty else { return }
        jobs[idx].stderr = ""
        appendOutput(jobID: jobID, stdout: OutputSessionFormatting.wrapStderr(pending))
    }

    /// 内置 `clear`：清空当前 Tab 输出，不启动 shell 进程。
    private func applyClearCommand(jobID: UUID, index: Int, cwd: String) {
        clearOutput(jobID: jobID)
        jobs[index].expandedContent = "clear"
        jobs[index].displayCommand = "clear"
        jobs[index].workingDirectory = cwd
        jobs[index].status = .succeeded
        jobs[index].exitCode = 0
        jobs[index].endedAt = Date()
        jobs[index].startedAt = nil
        jobs[index].process = nil
    }

    private func appendStderrStream(
        jobID: UUID,
        job: inout JobRecord,
        chunk: String,
        truncationNotice: String
    ) {
        if JobOutputSanitizer.shouldSuppressStderrChunk(chunk, scriptBody: job.expandedContent) {
            return
        }
        var state = stderrStreamStates[jobID] ?? StreamProgressOutput.StreamState()
        let hadPending = !state.pending.isEmpty
        let committed = StreamProgressOutput.ingest(chunk: chunk, state: &state)
        stderrStreamStates[jobID] = state

        let usesProgressRewrite = chunk.contains("\r") || hadPending || !state.pending.isEmpty
        if usesProgressRewrite {
            stripTrailingOpenStderrBlock(from: &job.stdout)
            if !committed.isEmpty {
                _ = OutputStreamLimiter.append(
                    stdout: &job.stdout,
                    stderr: &job.stderr,
                    truncated: &job.outputTruncated,
                    stdoutChunk: OutputSessionFormatting.wrapStderr(committed),
                    stderrChunk: nil,
                    truncationNotice: truncationNotice
                )
            }
            if !state.pending.isEmpty {
                _ = OutputStreamLimiter.append(
                    stdout: &job.stdout,
                    stderr: &job.stderr,
                    truncated: &job.outputTruncated,
                    stdoutChunk: OutputSessionFormatting.wrapStderr(state.pending),
                    stderrChunk: nil,
                    truncationNotice: truncationNotice
                )
            }
        } else if !committed.isEmpty {
            _ = OutputStreamLimiter.append(
                stdout: &job.stdout,
                stderr: &job.stderr,
                truncated: &job.outputTruncated,
                stdoutChunk: OutputSessionFormatting.wrapStderr(committed),
                stderrChunk: nil,
                truncationNotice: truncationNotice
            )
        }
    }

    private func flushStderrStreamTail(jobID: UUID) {
        guard var state = stderrStreamStates.removeValue(forKey: jobID) else { return }
        let tail = StreamProgressOutput.flush(state: &state)
        guard !tail.isEmpty else { return }
        stripTrailingOpenStderrBlock(from: &jobs, jobID: jobID)
        appendOutput(jobID: jobID, stderr: tail)
    }

    private func stripTrailingOpenStderrBlock(from stdout: inout String) {
        guard let openRange = stdout.range(of: OutputSessionFormatting.stderrOpenMarker, options: .backwards) else { return }
        let afterOpen = stdout[openRange.upperBound...]
        guard !afterOpen.contains(OutputSessionFormatting.stderrCloseMarker) else { return }
        stdout = String(stdout[..<openRange.lowerBound])
    }

    private func stripTrailingOpenStderrBlock(from jobs: inout [JobRecord], jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        stripTrailingOpenStderrBlock(from: &jobs[idx].stdout)
    }
}
