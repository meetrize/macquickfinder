import AppKit
import Foundation
import FileList
import UniformTypeIdentifiers

enum FileOperations {
    private static let finderCopyPasteboardType = NSPasteboard.PasteboardType("com.apple.finder.copy")
    @MainActor
    private static var activeTransferTask: Task<Void, Never>?

    /// 切换目录或新传输开始时取消仍在进行的后台复制 / 移动 / 粘贴。
    @MainActor
    static func cancelActiveTransfer() {
        activeTransferTask?.cancel()
        activeTransferTask = nil
        // 必须同步清理：若再包一层 Task，会在 beginTransfer 之后才执行 cancelAll，进度条会被立刻清掉。
        FileTransferCenter.shared.cancelAll()
    }

    /// 兼容旧调用名。
    @MainActor
    static func cancelActivePaste() {
        cancelActiveTransfer()
    }
    
    struct PasteboardState {
        let urls: [URL]
        let isCut: Bool
    }

    struct PasteCompletion {
        let inlineRenameURL: URL?
        let destinationURLs: [URL]
    }
    
    static func pasteboardState() -> PasteboardState {
        let pasteboard = NSPasteboard.general
        let urls = readFileURLs(from: pasteboard)
        let isCut = pasteboard.types?.contains(finderCopyPasteboardType) == true
        return PasteboardState(urls: urls, isCut: isCut)
    }
    
    static func pasteDestination(selectedItems: [FileItem], currentDirectoryPath: String) -> String {
        if selectedItems.count == 1,
           let item = selectedItems.first,
           item.isDirectory {
            return item.url.path
        }
        return currentDirectoryPath
    }
    
    static func canPaste(to destinationDirectory: URL) -> Bool {
        canPaste(with: pasteboardState(), to: destinationDirectory)
    }

    static func canPaste(
        with state: PasteboardState,
        to destinationDirectory: URL,
        hasCreatableContent: Bool? = nil
    ) -> Bool {
        if !state.urls.isEmpty {
            return canMoveItems(
                state.urls,
                to: destinationDirectory,
                allowSameDirectory: !state.isCut
            )
        }
        let canCreate = hasCreatableContent ?? (ClipboardFileCreation.contentKind() != nil)
        guard canCreate else { return false }
        return ClipboardFileCreation.canCreateFile(in: destinationDirectory, assumingContentAvailable: true)
    }
    
    static func canMoveItems(
        _ sourceURLs: [URL],
        to destinationDirectory: URL,
        allowSameDirectory: Bool = false
    ) -> Bool {
        if allowSameDirectory {
            let destURL = destinationDirectory.standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: destURL.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return false
            }
            for sourceURL in sourceURLs {
                guard FileManager.default.fileExists(atPath: sourceURL.standardizedFileURL.path) else {
                    return false
                }
            }
            return true
        }
        return moveBlockReason(for: sourceURLs, to: destinationDirectory) == nil
    }

    static func presentMoveBlockedAlert(_ reason: FavoritePathNormalization.MoveBlockReason) {
        let alert = NSAlert()
        alert.messageText = L10n.Alert.moveBlockedTitle
        alert.informativeText = L10n.Alert.moveBlockedMessage(reason)
        alert.alertStyle = .warning
        alert.runModal()
    }

    private static func moveBlockReason(
        for sourceURLs: [URL],
        to destinationDirectory: URL
    ) -> FavoritePathNormalization.MoveBlockReason? {
        FavoritePathNormalization.moveBlockReason(
            moving: sourceURLs.map { $0.standardizedFileURL.path },
            to: destinationDirectory.standardizedFileURL.path
        )
    }
    
    static func moveItems(
        _ sourceURLs: [URL],
        to destinationDirectory: URL,
        copy: Bool,
        completion: @escaping () -> Void
    ) {
        if let reason = moveBlockReason(for: sourceURLs, to: destinationDirectory) {
            presentMoveBlockedAlert(reason)
            return
        }

        Task { @MainActor in
            cancelActiveTransfer()
            DirectoryFSEventsMonitor.shared.noteUserInitiatedListingRefresh()

            let urlsForPlan = sourceURLs
            let destinationForPlan = destinationDirectory
            let copyForPlan = copy
            let (revealPolicy, weightPlan) = await Task.detached(priority: .utility) {
                let policy = FileTransferCenter.ProgressPolicy.revealPolicy(
                    urls: urlsForPlan,
                    copy: copyForPlan,
                    destination: destinationForPlan
                )
                let plan = FileTransferCenter.WeightPlan.make(urls: urlsForPlan)
                return (policy, plan)
            }.value
            let transferMode: FileTransferCenter.TransferMode = copy ? .copy : .move
            let sessionID = FileTransferCenter.shared.beginTransfer(
                mode: transferMode,
                total: sourceURLs.count,
                destination: destinationDirectory.path,
                weightPlan: weightPlan,
                deferredReveal: revealPolicy == .deferred
            )

            let urls = sourceURLs
            activeTransferTask = Task.detached(priority: .userInitiated) {
                let outcome = performTransfer(
                    urls: urls,
                    copy: copy,
                    to: destinationDirectory,
                    onProgress: { completed, total, fileName in
                        Task { @MainActor in
                            FileTransferCenter.shared.updateTransfer(
                                sessionID: sessionID,
                                completed: completed,
                                total: total,
                                currentName: fileName
                            )
                        }
                    }
                )
                await MainActor.run {
                    activeTransferTask = nil
                    FileTransferCenter.shared.finish(sessionID: sessionID)
                    guard !Task.isCancelled else { return }
                    finishDragTransfer(outcome: outcome, copy: copy, completion: completion)
                }
            }
        }
    }
    
    static func trashItems(_ sourceURLs: [URL], completion: @escaping () -> Void) {
        let outcome = trashURLsPreferringFileManager(sourceURLs)
        finishTrashOutcome(outcome, completion: completion)
    }
    
    private static let emptyTrashLock = NSLock()
    private static var isEmptyingTrash = false

    static func emptyTrash(completion: @escaping () -> Void) {
        emptyTrashLock.lock()
        let busy = isEmptyingTrash
        emptyTrashLock.unlock()
        guard !busy else { return }

        // 已空：直接成功，避免 Finder「empty trash」对空废纸篓报错。
        if !TrashLoader.hasContents() {
            TrashRestoreStore.removeAllRecords()
            completion()
            return
        }

        let alert = NSAlert()
        alert.messageText = L10n.Alert.emptyTrashTitle
        alert.informativeText = L10n.Alert.emptyTrashMessage
        alert.alertStyle = .warning
        let emptyButton = alert.addButton(withTitle: L10n.Action.emptyTrash)
        alert.addButton(withTitle: L10n.Action.cancel)
        alert.window.initialFirstResponder = emptyButton

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        emptyTrashLock.lock()
        if isEmptyingTrash {
            emptyTrashLock.unlock()
            return
        }
        isEmptyingTrash = true
        emptyTrashLock.unlock()

        Task.detached(priority: .userInitiated) {
            let outcome = performEmptyTrash()
            await MainActor.run {
                emptyTrashLock.lock()
                isEmptyingTrash = false
                emptyTrashLock.unlock()

                switch outcome {
                case .success:
                    TrashRestoreStore.removeAllRecords()
                    completion()
                case .failure(let message):
                    let errorAlert = NSAlert()
                    errorAlert.messageText = L10n.Alert.operationFailed
                    errorAlert.informativeText = message
                    errorAlert.alertStyle = .warning
                    errorAlert.runModal()
                }
            }
        }
    }

    private enum EmptyTrashOutcome {
        case success
        case failure(String)
    }

    /// 优先 FileManager 清倒（不堵主线程）；残留项再走 Finder。空废纸篓一律视为成功。
    private static func performEmptyTrash() -> EmptyTrashOutcome {
        _ = TrashLoader.removeContentsWithFileManager()
        if !TrashLoader.hasContents() {
            return .success
        }

        switch runFinderEmptyTrash() {
        case .success:
            return .success
        case .alreadyEmpty:
            return .success
        case .failure(let message):
            if !TrashLoader.hasContents() {
                return .success
            }
            return .failure(message)
        }
    }

    private enum FinderEmptyTrashResult {
        case success
        case alreadyEmpty
        case failure(String)
    }

    private static func runFinderEmptyTrash() -> FinderEmptyTrashResult {
        // 空废纸篓时 Finder 的 `empty trash` 会抛错；先判断 count 再执行。
        let script = """
        tell application "Finder"
            try
                if (count of items in the trash) is 0 then return "already_empty"
                empty the trash
                return "ok"
            on error errMsg number errNum
                try
                    if (count of items in the trash) is 0 then return "already_empty"
                end try
                error errMsg number errNum
            end try
        end tell
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return .failure(error.localizedDescription)
        }

        let output = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let errOutput = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if process.terminationStatus == 0 {
            if output.contains("already_empty") {
                return .alreadyEmpty
            }
            return .success
        }

        // 仅识别脚本显式返回 / 明确「已空」文案；泛化「无法完成此操作」留给上层按 hasContents 判定。
        if isBenignEmptyTrashFailure(output: output, errorOutput: errOutput) {
            return .alreadyEmpty
        }

        let message = errOutput.isEmpty
            ? (output.isEmpty ? L10n.Alert.operationFailed : output)
            : errOutput
        return .failure(message)
    }

    static func isBenignEmptyTrashFailure(output: String, errorOutput: String) -> Bool {
        let combined = (output + "\n" + errorOutput).lowercased()
        let markers = [
            "already_empty",
            "the trash is empty",
            "trash is empty",
            "废纸篓为空",
            "废纸篓是空的"
        ]
        return markers.contains { combined.contains($0.lowercased()) }
    }
    
    static func putBack(_ items: [FileItem], completion: @escaping () -> Void) {
        guard !items.isEmpty else { return }
        
        var restoredCount = 0
        var failedItems: [FileItem] = []
        
        for item in items {
            if restoreItem(item) {
                restoredCount += 1
            } else {
                failedItems.append(item)
            }
        }
        
        if failedItems.isEmpty {
            if let firstItem = items.first {
                notifyGitWorkingTreeIfNeeded(at: firstItem.url)
            }
            completion()
            return
        }
        
        if restoredCount > 0 {
            if let firstItem = items.first {
                notifyGitWorkingTreeIfNeeded(at: firstItem.url)
            }
            completion()
        }
        
        let alert = NSAlert()
        if failedItems.count == 1 {
            alert.messageText = L10n.Alert.putBackFailedTitle
            alert.informativeText = L10n.Alert.putBackFailedSingle(failedItems[0].name)
        } else {
            alert.messageText = L10n.Alert.putBackFailedTitle
            alert.informativeText = L10n.Alert.putBackFailedMultiple(failedItems.count)
        }
        alert.alertStyle = .warning
        alert.runModal()
    }
    
    private static func restoreItem(_ item: FileItem) -> Bool {
        let escapedPath = appleScriptEscapedPath(item.url.path)
        let finderScript = """
        tell application "Finder"
            put (POSIX file "\(escapedPath)") back
        end tell
        """
        if runFinderAppleScript(finderScript, showError: false) {
            TrashRestoreStore.removeRecord(forTrashedPath: item.url.path)
            return true
        }
        
        guard let record = TrashRestoreStore.record(forTrashedPath: item.url.path) else {
            return false
        }
        
        let destinationDirectory = URL(fileURLWithPath: record.originalDirectory, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: destinationDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }
        
        let destinationURL = uniqueDestinationURL(for: record.originalName, in: destinationDirectory)
        do {
            try FileManager.default.moveItem(at: item.url, to: destinationURL)
            TrashRestoreStore.removeRecord(forTrashedPath: item.url.path)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }
    
    static func deleteImmediately(_ items: [FileItem], completion: @escaping () -> Void) {
        guard !items.isEmpty else { return }
        
        let alert = NSAlert()
        if items.count == 1 {
            alert.messageText = L10n.Alert.deleteImmediatelySingle(items[0].name)
        } else {
            alert.messageText = L10n.Alert.deleteImmediatelyMultiple(items.count)
        }
        alert.informativeText = L10n.Alert.deleteImmediatelyMessage
        alert.alertStyle = .warning
        let deleteButton = alert.addButton(withTitle: L10n.Action.deleteImmediately)
        alert.addButton(withTitle: L10n.Action.cancel)
        alert.window.initialFirstResponder = deleteButton
        
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let urls = items.map(\.url)
        var removed: [URL] = []
        var needsPrivilege: [URL] = []

        for url in urls {
            do {
                try FileManager.default.removeItem(at: url)
                TrashRestoreStore.removeRecord(forTrashedPath: url.path)
                removed.append(url)
            } catch {
                if PrivilegedFileOperations.isPrivilegeEscalationCandidate(error) {
                    needsPrivilege.append(url)
                } else {
                    NSAlert(error: error).runModal()
                    if !removed.isEmpty {
                        recordOperation(.deleteImmediately(urls: removed))
                        notifyGitWorkingTreeIfNeeded(at: removed[0])
                        completion()
                    }
                    return
                }
            }
        }

        if !needsPrivilege.isEmpty {
            switch PrivilegedFileOperations.removeWithAdministratorPrivileges(needsPrivilege) {
            case .success:
                for url in needsPrivilege {
                    TrashRestoreStore.removeRecord(forTrashedPath: url.path)
                }
                removed.append(contentsOf: needsPrivilege)
            case .cancelled:
                break
            case .failure(let message):
                presentPrivilegedOperationFailure(message)
            }
        }

        guard !removed.isEmpty else { return }
        recordOperation(.deleteImmediately(urls: removed))
        if let firstURL = removed.first {
            notifyGitWorkingTreeIfNeeded(at: firstURL)
        }
        completion()
    }

    private enum TrashURLsOutcome {
        case completed(trashed: [URL])
        case cancelled(partial: [URL])
        case failed(partial: [URL], error: Error?, message: String?)
    }

    /// 先 `FileManager.trashItem`；权限不足时先试 Finder（可弹系统密码），再管理员提权 `mv`。
    private static func trashURLsPreferringFileManager(_ urls: [URL]) -> TrashURLsOutcome {
        var trashed: [URL] = []
        var needsPrivilege: [URL] = []

        for url in urls {
            do {
                var resultingURL: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
                TrashRestoreStore.recordTrash(
                    source: url,
                    resultingTrashedURL: resultingURL as URL?
                )
                trashed.append(url)
            } catch {
                if PrivilegedFileOperations.isPrivilegeEscalationCandidate(error) {
                    needsPrivilege.append(url)
                } else {
                    return .failed(partial: trashed, error: error, message: nil)
                }
            }
        }

        guard !needsPrivilege.isEmpty else {
            return .completed(trashed: trashed)
        }

        // Finder 删除与访达同源，常会直接弹出密码框；无自动化权限时静默失败再走提权。
        var remaining = needsPrivilege
        if trashURLsViaFinder(remaining) {
            for url in remaining {
                TrashRestoreStore.recordTrash(source: url, resultingTrashedURL: nil)
                trashed.append(url)
            }
            return .completed(trashed: trashed)
        }
        remaining = remaining.filter { FileManager.default.fileExists(atPath: $0.path) }
        let rescued = needsPrivilege.filter { url in
            !remaining.contains(where: { $0.path == url.path })
        }
        for url in rescued {
            TrashRestoreStore.recordTrash(source: url, resultingTrashedURL: nil)
            trashed.append(url)
        }
        guard !remaining.isEmpty else {
            return .completed(trashed: trashed)
        }

        switch PrivilegedFileOperations.moveToTrashWithAdministratorPrivileges(remaining) {
        case .success(let destinations):
            for (source, destination) in zip(remaining, destinations) {
                TrashRestoreStore.recordTrash(source: source, resultingTrashedURL: destination)
                trashed.append(source)
            }
            return .completed(trashed: trashed)
        case .cancelled:
            return .cancelled(partial: trashed)
        case .failure(let message):
            return .failed(partial: trashed, error: nil, message: message)
        }
    }

    private static func trashURLsViaFinder(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return true }
        let fileList = urls.map { url in
            "(POSIX file \"\(appleScriptEscapedPath(url.path))\" as alias)"
        }.joined(separator: ", ")
        let script = """
        tell application "Finder"
            delete {\(fileList)}
        end tell
        """
        guard runFinderAppleScript(script, showError: false) else { return false }
        return urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func finishTrashOutcome(
        _ outcome: TrashURLsOutcome,
        completion: @escaping () -> Void
    ) {
        let trashed: [URL]
        switch outcome {
        case .completed(let urls):
            trashed = urls
        case .cancelled(let partial):
            trashed = partial
        case .failed(let partial, let error, let message):
            if let error {
                NSAlert(error: error).runModal()
            } else if let message {
                presentPrivilegedOperationFailure(message)
            }
            trashed = partial
        }

        guard !trashed.isEmpty else { return }
        recordOperation(.trash(urls: trashed))
        if let firstURL = trashed.first {
            notifyGitWorkingTreeIfNeeded(at: firstURL)
        }
        completion()
    }

    private static func presentPrivilegedOperationFailure(_ message: String) {
        let alert = NSAlert()
        alert.messageText = L10n.Alert.operationFailed
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
    
    private static func runFinderAppleScript(_ source: String, showError: Bool = true) -> Bool {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return false }
        _ = script.executeAndReturnError(&error)
        
        if let error {
            guard showError else { return false }
            let message = error[NSAppleScript.errorMessage] as? String ?? L10n.Alert.operationFailed
            let alert = NSAlert()
            alert.messageText = L10n.Alert.operationFailed
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.runModal()
            return false
        }
        return true
    }
    
    private static func appleScriptEscapedPath(_ path: String) -> String {
        ShellQuoting.appleScriptString(path)
    }
    
    static func paste(
        to destinationDirectory: URL,
        completion: @escaping (PasteCompletion) -> Void
    ) {
        Task { @MainActor in
            cancelActiveTransfer()

            let state = pasteboardState()
            guard canPaste(with: state, to: destinationDirectory) else { return }

            DirectoryFSEventsMonitor.shared.noteUserInitiatedListingRefresh()

            if state.urls.isEmpty {
                let sessionID = FileTransferCenter.shared.beginCreatingFromClipboard(
                    destination: destinationDirectory.path
                )
                let createdURL = await ClipboardFileCreation.createFileAsync(
                    in: destinationDirectory,
                    pasteboard: .general
                )
                FileTransferCenter.shared.finish(sessionID: sessionID)
                guard let createdURL else {
                    ClipboardFileCreation.presentCreateFileFailure()
                    completion(PasteCompletion(inlineRenameURL: nil, destinationURLs: []))
                    return
                }
                recordOperation(.createFile(url: createdURL))
                notifyGitWorkingTreeIfNeeded(at: createdURL)
                completion(
                    PasteCompletion(
                        inlineRenameURL: createdURL,
                        destinationURLs: [createdURL]
                    )
                )
                return
            }

            let urls = state.urls
            let isCut = state.isCut
            let destinationForPlan = destinationDirectory
            let (revealPolicy, weightPlan) = await Task.detached(priority: .utility) {
                let policy = FileTransferCenter.ProgressPolicy.revealPolicy(
                    urls: urls,
                    copy: !isCut,
                    destination: destinationForPlan
                )
                let plan = FileTransferCenter.WeightPlan.make(urls: urls)
                return (policy, plan)
            }.value
            let sessionID = FileTransferCenter.shared.beginTransfer(
                mode: .paste,
                total: urls.count,
                destination: destinationDirectory.path,
                weightPlan: weightPlan,
                deferredReveal: revealPolicy == .deferred
            )
            activeTransferTask = Task.detached(priority: .userInitiated) {
                let outcome = performTransfer(
                    urls: urls,
                    copy: !isCut,
                    to: destinationDirectory,
                    onProgress: { completed, total, fileName in
                        Task { @MainActor in
                            FileTransferCenter.shared.updateTransfer(
                                sessionID: sessionID,
                                completed: completed,
                                total: total,
                                currentName: fileName
                            )
                        }
                    }
                )
                await MainActor.run {
                    activeTransferTask = nil
                    FileTransferCenter.shared.finish(sessionID: sessionID)
                    guard !Task.isCancelled else { return }
                    finishFilePaste(outcome: outcome, isCut: isCut, completion: completion)
                }
            }
        }
    }

    private struct TransferOutcome {
        let completedPairs: [RecordedFilePair]
        let error: Error?
    }

    private static func performTransfer(
        urls: [URL],
        copy: Bool,
        to destinationDirectory: URL,
        onProgress: ((Int, Int, String) -> Void)? = nil
    ) -> TransferOutcome {
        let fileManager = FileManager.default
        var completedPairs: [RecordedFilePair] = []

        for sourceURL in urls {
            if Task.isCancelled {
                return TransferOutcome(completedPairs: completedPairs, error: nil)
            }

            let destinationURL = uniqueDestinationURL(
                for: sourceURL.lastPathComponent,
                in: destinationDirectory
            )

            do {
                if copy {
                    try fileManager.copyItem(at: sourceURL, to: destinationURL)
                } else {
                    try fileManager.moveItem(at: sourceURL, to: destinationURL)
                }
                completedPairs.append(RecordedFilePair(source: sourceURL, destination: destinationURL))
                onProgress?(completedPairs.count, urls.count, sourceURL.lastPathComponent)
            } catch {
                return TransferOutcome(completedPairs: completedPairs, error: error)
            }
        }

        return TransferOutcome(completedPairs: completedPairs, error: nil)
    }

    @MainActor
    private static func finishDragTransfer(
        outcome: TransferOutcome,
        copy: Bool,
        completion: @escaping () -> Void
    ) {
        if let error = outcome.error {
            NSAlert(error: error).runModal()
            return
        }

        recordOperation(
            .transferItems(
                pairs: outcome.completedPairs,
                mode: copy ? .copy : .move
            )
        )
        if let firstDestination = outcome.completedPairs.first?.destination {
            notifyGitWorkingTreeIfNeeded(at: firstDestination)
        }
        completion()
    }

    @MainActor
    private static func finishFilePaste(
        outcome: TransferOutcome,
        isCut: Bool,
        completion: @escaping (PasteCompletion) -> Void
    ) {
        if let error = outcome.error {
            NSAlert(error: error).runModal()
            completion(PasteCompletion(inlineRenameURL: nil, destinationURLs: []))
            return
        }

        if isCut {
            clearCutPasteboard()
        }

        recordOperation(
            .paste(
                pairs: outcome.completedPairs,
                mode: isCut ? .move : .copy
            )
        )
        if let firstDestination = outcome.completedPairs.first?.destination {
            notifyGitWorkingTreeIfNeeded(at: firstDestination)
        }
        completion(
            PasteCompletion(
                inlineRenameURL: nil,
                destinationURLs: outcome.completedPairs.map(\.destination)
            )
        )
    }
    
    static func open(_ items: [FileItem], onNavigate: (String) -> Void) {
        guard let first = items.first else { return }

        if items.count == 1 {
            if first.isApplicationBundle {
                NSWorkspace.shared.open(first.url)
            } else if first.isDirectory {
                onNavigate(first.url.path)
            } else {
                NSWorkspace.shared.open(first.url)
            }
            return
        }
        
        for item in items where !item.isDirectory || item.isApplicationBundle {
            NSWorkspace.shared.open(item.url)
        }
        if let directory = items.first(where: { $0.isDirectory && !$0.isApplicationBundle }) {
            onNavigate(directory.url.path)
        }
    }
    
    static func openWith(_ item: FileItem) {
        openWith(url: item.url, fileName: item.name)
    }

    static func openWith(url: URL) {
        openWith(url: url, fileName: url.lastPathComponent)
    }

    private static func openWith(url: URL, fileName: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application, .applicationBundle]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = L10n.Alert.openWithChooseApp(fileName)
        panel.prompt = L10n.Alert.openWithPrompt

        guard panel.runModal() == .OK, let appURL = panel.url else { return }

        OpenWithRecentsStore.record(appURL: appURL, forFileURL: url)
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration)
    }

    static func openWithApplication(_ items: [FileItem], appURL: URL) {
        let urls = items.filter { !$0.isDirectory }.map(\.url)
        guard let primary = urls.first else { return }
        OpenWithRecentsStore.record(appURL: appURL, forFileURL: primary)
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: configuration)
    }
    
    static func cut(_ items: [FileItem]) {
        let urls = items.map(\.url)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        pasteboard.setPropertyList(
            urls.map(\.path),
            forType: finderCopyPasteboardType
        )
        recordOperation(.cut(sources: urls))
        notifyPasteboardAppearanceChanged()
    }
    
    static func copy(_ items: [FileItem]) {
        let urls = items.map(\.url)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        recordOperation(.copy(sources: urls))
        notifyPasteboardAppearanceChanged()
    }
    
    static func copyFilename(_ item: FileItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.name, forType: .string)
    }
    
    static func copyPaths(_ items: [FileItem]) {
        let paths = items.map(\.url.path).joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths, forType: .string)
    }
    
    static func delete(_ items: [FileItem], completion: @escaping () -> Void) {
        let alert = NSAlert()
        if items.count == 1 {
            alert.messageText = L10n.Alert.confirmDeleteSingle(items[0].name)
        } else {
            alert.messageText = L10n.Alert.confirmDeleteMultiple(items.count)
        }
        alert.informativeText = L10n.Alert.deleteToTrashMessage
        alert.alertStyle = .warning
        let deleteButton = alert.addButton(withTitle: L10n.Action.delete)
        alert.addButton(withTitle: L10n.Action.cancel)
        alert.window.initialFirstResponder = deleteButton
        
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let urls = items.map(\.url)
        let outcome = trashURLsPreferringFileManager(urls)
        finishTrashOutcome(outcome, completion: completion)
    }
    
    @discardableResult
    static func moveItem(_ item: FileItem, toNewName newName: String) -> Result<URL, Error> {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteInvalidFileNameError,
                userInfo: [NSLocalizedDescriptionKey: L10n.Error.emptyName]
            ))
        }
        guard trimmed != item.name else {
            return .success(item.url)
        }
        
        let newURL = item.url.deletingLastPathComponent().appendingPathComponent(trimmed)
        do {
            try FileManager.default.moveItem(at: item.url, to: newURL)
            recordOperation(.rename(source: item.url, destination: newURL))
            notifyGitWorkingTreeIfNeeded(at: newURL)
            return .success(newURL)
        } catch {
            return .failure(error)
        }
    }
    
    static func showInfo(_ items: [FileItem]) {
        Task { @MainActor in
            FilePropertiesWindowController.show(items: items)
        }
    }

    /// Opens Finder's Get Info (显示简介) windows for the given items via AppleScript.
    static func showFinderInfo(_ items: [FileItem]) {
        showFinderInfo(atPaths: items.map(\.url.path))
    }

    /// Opens Finder's Get Info (显示简介) windows for the given paths via AppleScript.
    static func showFinderInfo(atPaths paths: [String]) {
        let urls = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { return }

        Task { @MainActor in
            guard await FinderAutomationPermission.ensureAccess() else { return }

            var scriptLines = ["tell application \"Finder\""]
            for url in urls {
                let escaped = appleScriptEscapedPath(url.path)
                scriptLines.append(
                    "    open information window of (POSIX file \"\(escaped)\" as alias)"
                )
            }
            scriptLines.append("    activate")
            scriptLines.append("end tell")
            _ = runFinderAppleScript(scriptLines.joined(separator: "\n"))
        }
    }
    
    private static func buildInfoText(for item: FileItem) -> String {
        var lines: [String] = []
        
        if item.isDirectory {
            lines.append(L10n.Info.kindFolder)
        } else if item.url.pathExtension.isEmpty {
            lines.append(L10n.Info.kindFile)
        } else {
            lines.append(L10n.Info.kindExtensionFile(item.url.pathExtension.uppercased()))
        }
        
        lines.append(L10n.Info.size(item.sizeDisplay))
        lines.append(L10n.Info.location(item.url.deletingLastPathComponent().path))
        
        let keys: Set<URLResourceKey> = [
            .creationDateKey,
            .contentModificationDateKey,
            .isHiddenKey,
            .isReadableKey,
            .isWritableKey,
            .isExecutableKey,
            .typeIdentifierKey
        ]
        
        if let values = try? item.url.resourceValues(forKeys: keys) {
            if let created = values.creationDate {
                lines.append(L10n.Info.created(FileItemFormatters.formatDate(created)))
            }
            lines.append(L10n.Info.modified(item.dateDisplay))
            lines.append(L10n.Info.hidden(item.isHidden))
            
            if let attributes = try? FileManager.default.attributesOfItem(atPath: item.url.path),
               let permissions = attributes[.posixPermissions] as? Int {
                lines.append(
                    L10n.Info.permissions(
                        posixPermissionString(permissions),
                        String(format: "%04o", permissions)
                    )
                )
            }
            
            var access: [String] = []
            if values.isReadable == true { access.append(L10n.Info.accessReadable) }
            if values.isWritable == true { access.append(L10n.Info.accessWritable) }
            if values.isExecutable == true { access.append(L10n.Info.accessExecutable) }
            if !access.isEmpty {
                lines.append("\(L10n.Info.accessLabel)\(access.joined(separator: ", "))")
            }
            
            if let typeIdentifier = values.typeIdentifier {
                lines.append(L10n.Info.typeIdentifier(typeIdentifier))
            }
        }
        
        lines.append(L10n.Info.path(item.url.path))
        return lines.joined(separator: "\n")
    }
    
    private static func posixPermissionString(_ permissions: Int) -> String {
        let mode = permissions & 0o777
        let symbols = ["r", "w", "x"]
        var result = ""
        for shift in stride(from: 6, through: 0, by: -3) {
            for (index, symbol) in symbols.enumerated() {
                let bit = 1 << (shift + (2 - index))
                result += (mode & bit) != 0 ? symbol : "-"
            }
        }
        return result
    }
    
    private static func readFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        guard let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else {
            return []
        }
        return objects.map(\.standardizedFileURL)
    }
    
    private static func uniqueDestinationURL(for name: String, in directory: URL) -> URL {
        let fileManager = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }
        
        let baseName = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var counter = 1
        while fileManager.fileExists(atPath: candidate.path) {
            let newName: String
            if pathExtension.isEmpty {
                newName = "\(baseName) \(counter)"
            } else {
                newName = "\(baseName) \(counter).\(pathExtension)"
            }
            candidate = directory.appendingPathComponent(newName)
            counter += 1
        }
        return candidate
    }
    
    private static func clearCutPasteboard() {
        NSPasteboard.general.clearContents()
        notifyPasteboardAppearanceChanged()
    }

    private static func notifyPasteboardAppearanceChanged() {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                PasteboardPasteAvailability.shared.refreshNow()
            }
        } else {
            DispatchQueue.main.async {
                PasteboardPasteAvailability.shared.refreshNow()
            }
        }
    }

    private static func recordOperation(_ operation: RecordedOperation) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                OperationRecordingHub.record(operation)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    OperationRecordingHub.record(operation)
                }
            }
        }
    }

    private static func notifyGitWorkingTreeIfNeeded(at url: URL) {
        GitWorkingTreeRefreshCenter.notifyWorkingTreeMayHaveChanged(at: url.path)
    }
}
