import AppKit
import Foundation

@MainActor
enum AIActionApplier {
    /// 后台长驻进程（如 web server）在此时限内未退出，视为「已启动」并允许继续链式 open。
    private static let shellStartTimeout: TimeInterval = 8
    /// 外网页（含代理）常需更长时间；过短会误报「预览页面加载超时」。
    private static let openLoadTimeout: TimeInterval = 30
    private static let resultSummaryMaxChars = 4_000
    /// shell 命令写入摘要时的上限（避免 python heredoc 整页 HTML 塞进对话）。
    private static let resultCommandMaxChars = 480

    /// 执行已确认的建议（不再弹出系统对话框；确认 UI 由 AI 面板内联承担）。
    static func apply(
        _ suggestions: [AIFileActionSuggestion],
        cwd: String,
        chat: AIChatController,
        relatedAssistantMessageID: UUID? = nil,
        requireApproval: Bool = true,
        onProgress: (([AIFileActionSuggestion]) -> Void)? = nil
    ) async -> [AIFileActionSuggestion] {
        _ = requireApproval
        return await executeSequentially(
            suggestions,
            cwd: cwd,
            chat: chat,
            relatedAssistantMessageID: relatedAssistantMessageID,
            onProgress: onProgress
        )
    }

    /// 顺序执行：失败则停止后续已选项；shell/open 等待结果并把摘要贴回 AI 对话。
    static func executeSequentially(
        _ suggestions: [AIFileActionSuggestion],
        cwd: String,
        chat: AIChatController,
        relatedAssistantMessageID: UUID? = nil,
        onProgress: (([AIFileActionSuggestion]) -> Void)? = nil
    ) async -> [AIFileActionSuggestion] {
        var results = suggestions
        var summaries: [String] = []
        var stopRemaining = false
        let shellContext = ShellRunContext.make(
            chat: chat,
            relatedAssistantMessageID: relatedAssistantMessageID
        )

        for index in results.indices {
            if stopRemaining {
                break
            }
            var item = results[index]
            guard item.selected, item.status == .pending else { continue }

            do {
                let summary = try await performAsync(
                    item,
                    cwd: cwd,
                    chat: chat,
                    shellContext: shellContext.withActionIndex(index)
                )
                item.status = .applied
                results[index] = item
                summaries.append(summary)
                onProgress?(results)
            } catch let error as ApplyError where error == .cancelled {
                // 用户取消覆盖等：标为跳过并停止后续，避免切回面板后再次自动执行。
                item.status = .skipped
                results[index] = item
                summaries.append(skippedSummary(for: item))
                onProgress?(results)
                stopRemaining = true
            } catch {
                let message = error.localizedDescription
                item.status = .failed(message)
                results[index] = item
                summaries.append(failureSummary(for: item, message: message))
                onProgress?(results)
                stopRemaining = true
            }
        }

        if !summaries.isEmpty {
            chat.appendActionResultSummary(
                summaries.joined(separator: "\n\n"),
                relatedAssistantMessageID: relatedAssistantMessageID,
                status: localActionStatus(from: results),
                cwd: cwd,
                allowAutoVerifyContinue: true
            )
        }
        return results
    }

    nonisolated static func localActionStatus(from suggestions: [AIFileActionSuggestion]) -> AILocalActionStatus {
        var sawApplied = false
        var sawFailed = false
        var sawSkipped = false
        for item in suggestions {
            switch item.status {
            case .applied: sawApplied = true
            case .failed: sawFailed = true
            case .skipped: sawSkipped = true
            case .pending: break
            }
        }
        let distinct = [sawApplied, sawFailed, sawSkipped].filter(\.self).count
        if distinct > 1 { return .mixed }
        if sawFailed { return .failed }
        if sawSkipped { return .skipped }
        return .ok
    }

    /// 同步入口：仅适合无立即完成的文件操作；shell/open 会启动但不等待（兼容旧调用）。
    static func execute(
        _ suggestions: [AIFileActionSuggestion],
        cwd: String
    ) -> [AIFileActionSuggestion] {
        suggestions.map { item in
            guard item.selected, item.status == .pending else { return item }
            var next = item
            do {
                try performSyncCompatible(item, cwd: cwd)
                next.status = .applied
            } catch {
                next.status = .failed(error.localizedDescription)
            }
            return next
        }
    }

    static func markSelectedSkipped(
        _ suggestions: [AIFileActionSuggestion]
    ) -> [AIFileActionSuggestion] {
        suggestions.map { item in
            var copy = item
            if copy.selected && copy.status == .pending {
                copy.status = .skipped
            }
            return copy
        }
    }

    private struct ShellRunContext {
        var ownerLayoutID: UUID
        var sessionID: UUID?
        var userMessageID: UUID?
        var assistantMessageID: UUID?
        var userPromptExcerpt: String?
        var actionIndex: Int

        func withActionIndex(_ index: Int) -> ShellRunContext {
            var copy = self
            copy.actionIndex = index
            return copy
        }

        @MainActor
        static func make(
            chat: AIChatController,
            relatedAssistantMessageID: UUID?
        ) -> ShellRunContext {
            let layoutID = ActiveWindowLayoutCenter.shared.resolveLayoutForOutputPanel()?.layoutID
                ?? ActiveWindowLayoutCenter.shared.keyWindowLayout?.layoutID
                ?? UUID()
            let sessionID = chat.activeSessionID
            let messages = sessionID.flatMap { AISessionStore.shared.session(id: $0)?.messages } ?? []
            let userMessage: AIChatMessage? = {
                if let relatedAssistantMessageID,
                   let idx = messages.firstIndex(where: { $0.id == relatedAssistantMessageID }) {
                    return messages[..<idx].last(where: { $0.role == .user && $0.hiddenFromUI != true })
                }
                return messages.last(where: { $0.role == .user && $0.hiddenFromUI != true })
            }()
            let promptSource = userMessage?.displayPrompt ?? userMessage?.content
            return ShellRunContext(
                ownerLayoutID: layoutID,
                sessionID: sessionID,
                userMessageID: userMessage?.id,
                assistantMessageID: relatedAssistantMessageID,
                userPromptExcerpt: AIJobProvenance.makePromptExcerpt(promptSource),
                actionIndex: 0
            )
        }
    }

    private static func performAsync(
        _ item: AIFileActionSuggestion,
        cwd: String,
        chat: AIChatController,
        shellContext: ShellRunContext
    ) async throws -> String {
        switch item.op {
        case .shell:
            return try await runShellAndWait(
                command: item.shellCommand,
                cwd: cwd,
                context: shellContext
            )
        case .open:
            return try await openTargetAndWait(item.openTarget, cwd: cwd)
        case .archive:
            return try await runArchiveCompress(item, cwd: cwd)
        case .extract:
            return try await runArchiveExtract(item, cwd: cwd)
        case .write:
            try await performWrite(
                item,
                cwd: cwd,
                chat: chat,
                relatedAssistantMessageID: shellContext.assistantMessageID
            )
            return successSummary(for: item)
        case .rename, .move, .copy, .duplicate, .mkdir, .delete, .trash,
             .tag, .untag, .navigate, .select, .reveal:
            try performFileOp(item, cwd: cwd)
            return successSummary(for: item)
        case .unknown:
            throw ApplyError.unsupported
        }
    }

    private static func performSyncCompatible(
        _ item: AIFileActionSuggestion,
        cwd: String
    ) throws {
        switch item.op {
        case .shell:
            let command = item.shellCommand
            guard !command.isEmpty else { throw ApplyError.invalidPaths }
            _ = startShell(command: command, cwd: cwd, context: nil)
        case .open:
            let url = try resolveOpenURL(item.openTarget, cwd: cwd)
            if isWebURL(url) {
                Task { @MainActor in
                    _ = await AIURLPreviewController.shared.presentAndLoad(
                        url,
                        timeout: openLoadTimeout
                    )
                }
            } else {
                guard NSWorkspace.shared.open(url) else { throw ApplyError.openFailed }
            }
        case .archive, .extract:
            // 异步 Job；同步入口仅标记不支持，请走 apply/executeSequentially。
            throw ApplyError.unsupported
        case .write:
            // 同步入口：需要批准时无法内联确认，直接失败提示走异步 apply。
            try performWriteSyncCompatible(item, cwd: cwd)
        case .rename, .move, .copy, .duplicate, .mkdir, .delete, .trash,
             .tag, .untag, .navigate, .select, .reveal:
            try performFileOp(item, cwd: cwd)
        case .unknown:
            throw ApplyError.unsupported
        }
    }

    private static func performWrite(
        _ item: AIFileActionSuggestion,
        cwd: String,
        chat: AIChatController,
        relatedAssistantMessageID: UUID?
    ) async throws {
        let fm = FileManager.default
        let path = resolve(item.path ?? item.to, cwd: cwd)
        guard !path.isEmpty else { throw ApplyError.invalidPaths }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        if fm.fileExists(atPath: path) {
            let allowWithoutPrompt = !chat.requireFileOpApproval
            if !allowWithoutPrompt {
                let allowed = await chat.awaitFileOpConfirmation(
                    kind: .overwrite,
                    fileName: url.lastPathComponent,
                    path: path,
                    relatedAssistantMessageID: relatedAssistantMessageID
                )
                guard allowed else { throw ApplyError.cancelled }
            }
        }
        let body = item.content ?? ""
        guard let data = body.data(using: .utf8) else { throw ApplyError.invalidPaths }
        try data.write(to: url, options: [.atomic])
    }

    /// 同步 write：仅当已关闭「文件操作需批准」或目标不存在时允许；否则取消。
    private static func performWriteSyncCompatible(
        _ item: AIFileActionSuggestion,
        cwd: String
    ) throws {
        let fm = FileManager.default
        let path = resolve(item.path ?? item.to, cwd: cwd)
        guard !path.isEmpty else { throw ApplyError.invalidPaths }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        if fm.fileExists(atPath: path) {
            let requireApproval: Bool = {
                if UserDefaults.standard.object(forKey: AppPreferences.AI.requireFileOpApproval) == nil {
                    return true
                }
                return UserDefaults.standard.bool(forKey: AppPreferences.AI.requireFileOpApproval)
            }()
            if requireApproval {
                throw ApplyError.cancelled
            }
        }
        let body = item.content ?? ""
        guard let data = body.data(using: .utf8) else { throw ApplyError.invalidPaths }
        try data.write(to: url, options: [.atomic])
    }

    private static func performFileOp(_ item: AIFileActionSuggestion, cwd: String) throws {
        let fm = FileManager.default
        switch item.op {
        case .rename:
            let from = resolve(item.from, cwd: cwd)
            let toName = item.to?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !from.isEmpty, !toName.isEmpty else {
                throw ApplyError.invalidPaths
            }
            let source = URL(fileURLWithPath: from)
            let dest: URL
            if toName.contains("/") {
                dest = URL(fileURLWithPath: resolve(toName, cwd: cwd))
            } else {
                dest = source.deletingLastPathComponent().appendingPathComponent(toName)
            }
            try fm.moveItem(at: source, to: dest)
        case .move:
            let from = resolve(item.from, cwd: cwd)
            let to = resolve(item.to ?? item.path, cwd: cwd)
            guard !from.isEmpty, !to.isEmpty else { throw ApplyError.invalidPaths }
            let source = URL(fileURLWithPath: from)
            var dest = URL(fileURLWithPath: to)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dest.path, isDirectory: &isDir), isDir.boolValue {
                dest = dest.appendingPathComponent(source.lastPathComponent)
            }
            try fm.moveItem(at: source, to: dest)
        case .copy:
            try performCopy(item, cwd: cwd)
        case .duplicate:
            try performDuplicate(item, cwd: cwd)
        case .mkdir:
            let path = resolve(item.path ?? item.to, cwd: cwd)
            guard !path.isEmpty else { throw ApplyError.invalidPaths }
            try fm.createDirectory(
                at: URL(fileURLWithPath: path),
                withIntermediateDirectories: true
            )
        case .write:
            // 异步路径走 performWrite；同步兼容走 performWriteSyncCompatible。
            throw ApplyError.unsupported
        case .delete, .trash:
            let path = resolve(item.path ?? item.from, cwd: cwd)
            guard !path.isEmpty else { throw ApplyError.invalidPaths }
            try fm.trashItem(
                at: URL(fileURLWithPath: path),
                resultingItemURL: nil
            )
        case .tag:
            try performTag(item, cwd: cwd, merging: true)
        case .untag:
            try performTag(item, cwd: cwd, merging: false)
        case .navigate:
            let path = resolve(item.path ?? item.to ?? item.from, cwd: cwd)
            guard !path.isEmpty else { throw ApplyError.invalidPaths }
            var target = path
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue {
                target = (path as NSString).deletingLastPathComponent
            }
            try AIActionNavigationBridge.requestNavigate(path: target)
        case .select:
            let rawPaths = item.paths?.isEmpty == false
                ? (item.paths ?? [])
                : item.resolvedPaths
            let resolved = rawPaths.map { resolve($0, cwd: cwd) }.filter { !$0.isEmpty }
            guard !resolved.isEmpty else { throw ApplyError.invalidPaths }
            try AIActionNavigationBridge.requestSelect(paths: resolved)
        case .reveal:
            let rawPaths = item.paths?.isEmpty == false
                ? (item.paths ?? [])
                : item.resolvedPaths
            let resolved = rawPaths.map { resolve($0, cwd: cwd) }.filter { !$0.isEmpty }
            guard !resolved.isEmpty else { throw ApplyError.invalidPaths }
            try AIActionNavigationBridge.reveal(paths: resolved)
        case .shell, .open, .archive, .extract, .unknown:
            throw ApplyError.unsupported
        }
    }

    private static func performCopy(_ item: AIFileActionSuggestion, cwd: String) throws {
        let fm = FileManager.default
        let from = resolve(item.from ?? item.path, cwd: cwd)
        let to = resolve(item.to, cwd: cwd)
        guard !from.isEmpty, !to.isEmpty else { throw ApplyError.invalidPaths }
        let source = URL(fileURLWithPath: from)
        var dest = URL(fileURLWithPath: to)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: dest.path, isDirectory: &isDir), isDir.boolValue {
            dest = dest.appendingPathComponent(source.lastPathComponent)
        }
        if fm.fileExists(atPath: dest.path) {
            throw ApplyError.targetExists(dest.lastPathComponent)
        }
        let parent = dest.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try fm.copyItem(at: source, to: dest)
    }

    private static func performDuplicate(_ item: AIFileActionSuggestion, cwd: String) throws {
        let fm = FileManager.default
        let path = resolve(item.path ?? item.from, cwd: cwd)
        guard !path.isEmpty else { throw ApplyError.invalidPaths }
        let source = URL(fileURLWithPath: path)
        guard fm.fileExists(atPath: path) else { throw ApplyError.invalidPaths }
        let dest = uniqueDuplicateURL(for: source)
        try fm.copyItem(at: source, to: dest)
    }

    private static func uniqueDuplicateURL(for source: URL) -> URL {
        let directory = source.deletingLastPathComponent()
        let name = source.lastPathComponent
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let copyBase = "\(base) copy"
        let firstName = ext.isEmpty ? copyBase : "\(copyBase).\(ext)"
        var candidate = directory.appendingPathComponent(firstName)
        if !FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        var counter = 2
        while true {
            let numbered = ext.isEmpty ? "\(copyBase) \(counter)" : "\(copyBase) \(counter).\(ext)"
            candidate = directory.appendingPathComponent(numbered)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }

    private static func performTag(
        _ item: AIFileActionSuggestion,
        cwd: String,
        merging: Bool
    ) throws {
        let path = resolve(item.path ?? item.from, cwd: cwd)
        guard !path.isEmpty else { throw ApplyError.invalidPaths }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { throw ApplyError.invalidPaths }

        let incoming = (item.tags ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let existing = (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []

        let next: [String]
        if merging {
            guard !incoming.isEmpty else { throw ApplyError.invalidPaths }
            var seen = Set(existing.map { $0.lowercased() })
            var merged = existing
            for tag in incoming where !seen.contains(tag.lowercased()) {
                merged.append(tag)
                seen.insert(tag.lowercased())
            }
            next = merged
        } else if incoming.isEmpty {
            next = []
        } else {
            let remove = Set(incoming.map { $0.lowercased() })
            next = existing.filter { !remove.contains($0.lowercased()) }
        }

        do {
            try FinderMetadataWriter.setTags(for: url, tags: next)
        } catch {
            throw ApplyError.tagFailed(error.localizedDescription)
        }
    }

    private static func runArchiveCompress(
        _ item: AIFileActionSuggestion,
        cwd: String
    ) async throws -> String {
        let rawPaths = item.paths?.isEmpty == false
            ? (item.paths ?? [])
            : item.resolvedPaths
        let resolved = rawPaths.map { resolve($0, cwd: cwd) }.filter { !$0.isEmpty }
        guard !resolved.isEmpty else { throw ApplyError.invalidPaths }

        let items = FileItem.resolveSelection(ids: Set(resolved), from: [])
        guard !items.isEmpty else { throw ApplyError.invalidPaths }

        let workingDirectory = URL(fileURLWithPath: cwd.isEmpty ? items[0].url.deletingLastPathComponent().path : cwd)
        let destination: URL
        if let to = item.to?.trimmingCharacters(in: .whitespacesAndNewlines), !to.isEmpty {
            let destPath = resolve(to, cwd: cwd)
            destination = URL(fileURLWithPath: destPath)
            if FileManager.default.fileExists(atPath: destination.path) {
                throw ApplyError.targetExists(destination.lastPathComponent)
            }
        } else {
            destination = ArchiveOperations.uniqueArchiveDestination(for: items, in: workingDirectory)
        }

        let resultURL: URL = try await withCheckedThrowingContinuation { continuation in
            Task { @MainActor in
                ArchiveOperations.compress(
                    items: items,
                    to: destination,
                    workingDirectory: workingDirectory
                ) { result in
                    continuation.resume(with: result)
                }
            }
        }
        return "[MeoFind archive]\n\(resultURL.path)\nstatus: ok"
    }

    private static func runArchiveExtract(
        _ item: AIFileActionSuggestion,
        cwd: String
    ) async throws -> String {
        let archivePath = resolve(item.path ?? item.from, cwd: cwd)
        guard !archivePath.isEmpty else { throw ApplyError.invalidPaths }
        let archives = FileItem.resolveSelection(ids: [archivePath], from: [])
        guard let archive = archives.first, ArchiveOperations.isArchive(archive) else {
            throw ApplyError.invalidPaths
        }

        let mode: ArchiveExtractMode
        if let to = item.to?.trimmingCharacters(in: .whitespacesAndNewlines), !to.isEmpty {
            mode = .destination(URL(fileURLWithPath: resolve(to, cwd: cwd)))
        } else {
            mode = .here
        }

        let urls: [URL] = try await withCheckedThrowingContinuation { continuation in
            Task { @MainActor in
                ArchiveOperations.extract(
                    archives: [archive],
                    mode: mode,
                    navigateIntoResult: false
                ) { result in
                    continuation.resume(with: result)
                }
            }
        }
        let detail = urls.map(\.path).joined(separator: "\n")
        return "[MeoFind extract]\n\(detail)\nstatus: ok"
    }

    private static func runShellAndWait(
        command: String,
        cwd: String,
        context: ShellRunContext
    ) async throws -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ApplyError.invalidPaths }

        // 脱管风险确认改在 AI 面板内联（AISuggestedActionsView），此处不再弹系统对话框。

        let jobID = startShell(command: trimmed, cwd: cwd, context: context)
        let (status, job) = await JobStore.shared.waitUntilFinished(
            jobID: jobID,
            timeout: shellStartTimeout
        )

        switch status {
        case .succeeded:
            return shellSummary(command: trimmed, job: job, outcome: .exited(code: job?.exitCode ?? 0))
        case .failed:
            let detail = shellFailureDetail(from: job)
            throw ApplyError.shellFailed(detail)
        case .cancelled:
            throw ApplyError.cancelled
        case .running, .queued:
            // 超时仍在跑：当作后台服务已启动，允许后续 open。
            return shellSummary(command: trimmed, job: job, outcome: .stillRunning)
        }
    }

    @discardableResult
    private static func startShell(
        command: String,
        cwd: String,
        context: ShellRunContext?
    ) -> UUID {
        let detachRisk = AIShellDetachRisk.detects(command)
        let provenance: AIJobProvenance
        if let ctx = context {
            provenance = AIJobProvenance(
                ownerLayoutID: ctx.ownerLayoutID,
                sessionID: ctx.sessionID,
                userMessageID: ctx.userMessageID,
                assistantMessageID: ctx.assistantMessageID,
                actionIndex: ctx.actionIndex,
                purposeTitle: AIJobProvenance.makePurposeTitle(
                    promptExcerpt: ctx.userPromptExcerpt,
                    command: command
                ),
                userPromptExcerpt: ctx.userPromptExcerpt,
                detachRisk: detachRisk
            )
        } else {
            provenance = AIJobProvenance(
                ownerLayoutID: ActiveWindowLayoutCenter.shared.keyWindowLayout?.layoutID ?? UUID(),
                sessionID: nil,
                userMessageID: nil,
                assistantMessageID: nil,
                actionIndex: nil,
                purposeTitle: AIJobProvenance.makePurposeTitle(promptExcerpt: nil, command: command),
                userPromptExcerpt: nil,
                detachRisk: detachRisk
            )
        }

        let jobID = JobStore.shared.createJob(
            snippetName: provenance.purposeTitle,
            displayCommand: command,
            source: .aiAction,
            expandedContent: command,
            workingDirectory: cwd,
            provenance: provenance
        )

        NotificationCenter.default.post(
            name: .outputPanelCommandExecuted,
            object: nil,
            userInfo: ["jobID": jobID, "command": command]
        )

        if let layout = ActiveWindowLayoutCenter.shared.resolveLayoutForOutputPanel() {
            ActiveWindowLayoutCenter.shared.showOutputPanel(on: layout)
        }

        JobStore.shared.appendOutput(
            jobID: jobID,
            stdout: OutputSessionFormatting.prompt(cwd: cwd, command: command)
        )

        let snippet = SnippetDefaults.inPlaceShellSnippet
        JobStore.shared.scheduleShellRun(
            snippet: snippet,
            expandedContent: command,
            jobID: jobID,
            workingDirectory: cwd
        )
        return jobID
    }

    private static func openTargetAndWait(_ raw: String, cwd: String) async throws -> String {
        let url = try resolveOpenURL(raw, cwd: cwd)
        if isWebURL(url) {
            let result = await AIURLPreviewController.shared.presentAndLoad(
                url,
                timeout: openLoadTimeout
            )
            switch result {
            case .succeeded(let title, let finalURL, let pageText):
                var detail = "title: \(title)\nfinal: \(finalURL.absoluteString)"
                if pageText.isEmpty {
                    detail += "\npage_text: unavailable"
                } else {
                    detail += "\n--- page ---\n\(pageText)"
                }
                return openSummary(
                    requested: url.absoluteString,
                    status: "loaded",
                    detail: detail
                )
            case .failed(let message):
                throw ApplyError.openFailedDetail(message)
            case .timedOut:
                throw ApplyError.openTimedOutDetail(AIURLPreviewController.shared.lastError
                    ?? L10n.AI.Actions.openTimedOut)
            }
        }

        // 本地路径：可预览 → 本窗预览；目录 → navigate；其余才走系统打开。
        let fileURL = url.isFileURL ? url : URL(fileURLWithPath: url.path)
        switch localOpenRoute(for: fileURL) {
        case .navigateDirectory(let path):
            try AIActionNavigationBridge.requestNavigate(path: path)
            return openSummary(
                requested: path,
                status: "ok",
                detail: "navigated: \(path)"
            )
        case .openInPreview(let path):
            try AIActionNavigationBridge.requestOpenInPreview(path: path)
            // 验收采证：仅 HTML 离屏抓可见正文（图表/看板假完成依赖此证据）。
            var detail = path
            let previewURL = URL(fileURLWithPath: path)
            let ext = previewURL.pathExtension.lowercased()
            if ["html", "htm", "xhtml"].contains(ext) {
                let pageText = await AILocalHTMLPageProbe.captureVisibleText(fileURL: previewURL)
                if pageText.isEmpty {
                    detail += "\npage_text: unavailable"
                } else {
                    detail += "\n--- page ---\n\(pageText)"
                }
            }
            return openSummary(
                requested: path,
                status: "opened_in_preview",
                detail: detail
            )
        case .openExternally(let target):
            guard NSWorkspace.shared.open(target) else { throw ApplyError.openFailed }
            return openSummary(
                requested: target.absoluteString,
                status: "opened_externally",
                detail: target.path
            )
        }
    }

    /// 本地 `open` 路由（供单测断言：可预览文件不走必然回跳的系统打开）。
    enum LocalOpenRoute: Equatable {
        case navigateDirectory(String)
        case openInPreview(String)
        case openExternally(URL)
    }

    static func localOpenRoute(for url: URL) -> LocalOpenRoute {
        let fileURL = url.isFileURL ? url : URL(fileURLWithPath: url.path)
        let path = (fileURL.path as NSString).standardizingPath
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        if exists, isDirectory.boolValue {
            return .navigateDirectory(path)
        }
        if exists, ExternalPreviewFileClassifier.isExternalPreviewCandidate(fileURL) {
            return .openInPreview(path)
        }
        return .openExternally(fileURL)
    }

    private static func resolveOpenURL(_ raw: String, cwd: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ApplyError.invalidPaths }

        if let parsed = URL(string: trimmed),
           let scheme = parsed.scheme?.lowercased(),
           ["http", "https", "file"].contains(scheme) {
            return parsed
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: (trimmed as NSString).standardizingPath)
        }

        let resolved = resolve(trimmed, cwd: cwd)
        if FileManager.default.fileExists(atPath: resolved) {
            return URL(fileURLWithPath: resolved)
        }
        if let parsed = URL(string: trimmed), parsed.scheme != nil {
            return parsed
        }
        if trimmed.contains("://") {
            guard let parsed = URL(string: trimmed) else { throw ApplyError.invalidPaths }
            return parsed
        }
        if trimmed.hasPrefix("localhost") || trimmed.hasPrefix("127.0.0.1") {
            guard let parsed = URL(string: "http://\(trimmed)") else { throw ApplyError.invalidPaths }
            return parsed
        }
        return URL(fileURLWithPath: resolve(trimmed, cwd: cwd))
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    private static func resolve(_ raw: String?, cwd: String) -> String {
        guard let raw else { return "" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        if trimmed.hasPrefix("/") {
            return (trimmed as NSString).standardizingPath
        }
        let joined = (cwd as NSString).appendingPathComponent(trimmed)
        return (joined as NSString).standardizingPath
    }

    private enum ShellOutcome {
        case exited(code: Int32)
        case stillRunning
    }

    private static func shellSummary(
        command: String,
        job: JobRecord?,
        outcome: ShellOutcome
    ) -> String {
        let commandForSummary: String
        if command.count <= resultCommandMaxChars {
            commandForSummary = command
        } else {
            commandForSummary = String(command.prefix(resultCommandMaxChars))
                + "\n… (\(command.count - resultCommandMaxChars) more chars)"
        }
        var lines: [String] = [
            "[MeoFind shell]",
            "$ \(commandForSummary)",
        ]
        if let jobID = job?.id {
            lines.append("jobID: \(jobID.uuidString)")
        }
        switch outcome {
        case .exited(let code):
            lines.append("exit: \(code)")
        case .stillRunning:
            lines.append("status: still running (after \(Int(shellStartTimeout))s) — treated as started")
        }
        let output = truncatedOutput(from: job)
        if !output.isEmpty {
            lines.append("--- output ---")
            lines.append(output)
        }
        return lines.joined(separator: "\n")
    }

    private static func shellFailureDetail(from job: JobRecord?) -> String {
        let output = truncatedOutput(from: job)
        if !output.isEmpty { return output }
        if let code = job?.exitCode {
            return "exit \(code)"
        }
        return L10n.AI.Actions.shellFailed
    }

    private static func truncatedOutput(from job: JobRecord?) -> String {
        guard let job else { return "" }
        // markFinished 会把 stderr 并入 stdout；再拼一次 stderr 以防失败路径未合并。
        let combined = [job.stdout, job.stderr]
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !combined.isEmpty else { return "" }
        if combined.count <= resultSummaryMaxChars {
            return combined
        }
        let prefix = String(combined.prefix(resultSummaryMaxChars))
        return prefix + "\n… (\(combined.count - resultSummaryMaxChars) more chars)"
    }

    private static func openSummary(requested: String, status: String, detail: String) -> String {
        """
        [MeoFind open]
        url: \(requested)
        status: \(status)
        \(detail)
        """
    }

    private static func successSummary(for item: AIFileActionSuggestion) -> String {
        "[MeoFind \(item.op.rawValue)]\n\(item.displaySummary)\nstatus: ok"
    }

    private static func failureSummary(for item: AIFileActionSuggestion, message: String) -> String {
        if item.op == .open {
            let target = item.openTarget.isEmpty ? item.targetDetail : item.openTarget
            let timedOut = message == L10n.AI.Actions.openTimedOut
                || message.hasPrefix(L10n.AI.Actions.openTimedOut)
            let status = timedOut ? "timed_out" : "failed"
            return openSummary(
                requested: target,
                status: status,
                detail: "error: \(message)"
            )
        }
        return "[MeoFind \(item.op.rawValue)]\n\(item.displaySummary)\nstatus: failed\nerror: \(message)"
    }

    private static func skippedSummary(for item: AIFileActionSuggestion) -> String {
        "[MeoFind \(item.op.rawValue)]\n\(item.displaySummary)\nstatus: skipped\nreason: \(L10n.AI.Actions.statusSkipped)"
    }

    private enum ApplyError: LocalizedError, Equatable {
        case invalidPaths
        case unsupported
        case cancelled
        case openFailed
        case openFailedDetail(String)
        case openTimedOut
        case openTimedOutDetail(String)
        case shellFailed(String)
        case targetExists(String)
        case tagFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidPaths: return L10n.AI.Actions.invalidPaths
            case .unsupported: return L10n.AI.Actions.unsupportedOp
            case .cancelled: return L10n.AI.Actions.statusSkipped
            case .openFailed: return L10n.AI.Actions.openFailed
            case .openFailedDetail(let message): return message
            case .openTimedOut: return L10n.AI.Actions.openTimedOut
            case .openTimedOutDetail(let message): return message
            case .shellFailed(let detail):
                return detail.isEmpty ? L10n.AI.Actions.shellFailed : detail
            case .targetExists(let name):
                return L10n.AI.Actions.targetExists(name)
            case .tagFailed(let message):
                return message.isEmpty ? L10n.AI.Actions.tagFailed : message
            }
        }
    }
}
