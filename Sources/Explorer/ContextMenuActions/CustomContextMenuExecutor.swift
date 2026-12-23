import AppKit
import Foundation
import FileList

@MainActor
enum CustomContextMenuExecutor {
    static func perform(
        _ item: ContextMenuActionItem,
        context: ContextMenuBuildContext
    ) {
        guard item.actionKind != .separator else { return }

        if needsConfirm(item) {
            let title = L10n.ContextMenu.confirmTitle
            let message = L10n.ContextMenu.confirmMessage(item.title)
            guard DestructiveActionConfirmer.confirmDestructiveSnippet(
                title: title,
                message: message
            ) else { return }
        }

        switch item.actionKind {
        case .separator:
            break
        case .openWithApp:
            runOpenWithApp(item, context: context)
        case .runShell:
            runShell(item, context: context)
        case .runSnippet:
            runSnippet(item, context: context)
        case .revealInFinder:
            let paths: [String]
            if context.surface == .blank {
                paths = [context.cwd]
            } else {
                paths = context.selectedItems.map(\.url.path)
            }
            for path in paths {
                FinderHelper.reveal(at: path)
            }
        case .copyToPath, .moveToPath:
            runCopyOrMove(item, context: context, copy: item.actionKind == .copyToPath)
        }
    }

    private static func needsConfirm(_ item: ContextMenuActionItem) -> Bool {
        switch item.confirm {
        case .never:
            return false
        case .always:
            return true
        case .destructiveOnly:
            if item.actionKind == .moveToPath { return true }
            if item.actionKind == .runShell,
               let cmd = item.shellCommand,
               looksDestructive(cmd) {
                return true
            }
            return false
        }
    }

    private static func looksDestructive(_ command: String) -> Bool {
        let lower = command.lowercased()
        let needles = ["rm ", "rm\t", "rm -", "mv ", "unlink", "shred", "dd ", "> /dev/"]
        return needles.contains { lower.contains($0) }
    }

    private static func runOpenWithApp(
        _ item: ContextMenuActionItem,
        context: ContextMenuBuildContext
    ) {
        let path = item.applicationPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else {
            presentError(L10n.ContextMenu.errorNoApp)
            return
        }
        let action = CustomOpenAppAction(
            displayName: item.title,
            applicationPath: path,
            bundleIdentifier: item.bundleIdentifier,
            deliveryMode: .openFiles,
            selectionPolicy: {
                switch item.openAppMode {
                case .openSelection: return .requireSelection
                case .launchOnly: return .passSelectionIfAvailable
                case .openCwd: return .passCurrentDirectory
                }
            }(),
            enabled: true
        )
        // launchOnly：清空选中以触发「仅启动」。
        let selected: [FileItem]
        switch item.openAppMode {
        case .launchOnly:
            selected = []
        case .openSelection, .openCwd:
            selected = context.selectedItems
        }
        let toolbarContext = ToolbarActionContext(cwd: context.cwd, selectedItems: selected)
        do {
            if item.openAppMode == .launchOnly {
                let appURL = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: appURL.path) else {
                    throw ToolbarActionError.applicationMissing(item.title)
                }
                NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            } else {
                try OpenAppExecutor.run(action, context: toolbarContext)
            }
        } catch ToolbarActionError.requiresSelection {
            presentError(L10n.ContextMenu.errorNeedsSelection)
        } catch ToolbarActionError.applicationMissing(let name) {
            OpenAppExecutor.presentApplicationMissingAlert(name: name)
        } catch {
            presentError(error.localizedDescription)
        }
    }

    private static func runShell(
        _ item: ContextMenuActionItem,
        context: ContextMenuBuildContext
    ) {
        let command = item.shellCommand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !command.isEmpty else {
            presentError(L10n.ContextMenu.errorNoShell)
            return
        }
        let workDir: SnippetWorkingDirectory
        switch item.shellWorkingDirectory {
        case .currentDirectory:
            workDir = .cwd
        case .firstSelectionParent:
            workDir = .selectedParent
        case .fixedPath:
            let fixed = item.shellFixedWorkingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            workDir = fixed.isEmpty ? .cwd : .fixedPath(fixed)
        }
        let snippet = Snippet(
            name: item.title,
            scriptType: .shell,
            scope: .anytime,
            content: command,
            workingDirectory: workDir
        )
        let execContext = SnippetExecutionContext(
            cwd: context.cwd,
            selectedItems: context.selectedItems
        )
        SnippetExecutor.shared.executeFromMenu(snippet, context: execContext)
    }

    private static func runSnippet(
        _ item: ContextMenuActionItem,
        context: ContextMenuBuildContext
    ) {
        guard let id = item.snippetID else {
            presentError(L10n.ContextMenu.errorNoSnippet)
            return
        }
        SnippetStore.shared.ensureLoaded()
        guard let snippet = SnippetStore.shared.snippet(id: id) else {
            presentError(L10n.ContextMenu.errorSnippetMissing)
            return
        }
        let execContext = SnippetExecutionContext(
            cwd: context.cwd,
            selectedItems: context.selectedItems
        )
        SnippetExecutor.shared.executeFromMenu(snippet, context: execContext)
    }

    private static func runCopyOrMove(
        _ item: ContextMenuActionItem,
        context: ContextMenuBuildContext,
        copy: Bool
    ) {
        let sources = context.selectedItems.map(\.url)
        guard !sources.isEmpty else {
            presentError(L10n.ContextMenu.errorNeedsSelection)
            return
        }
        let destination: URL
        if item.pickDestinationEachTime {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.prompt = L10n.ContextMenu.chooseDestination
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        } else {
            let path = item.destinationPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !path.isEmpty else {
                presentError(L10n.ContextMenu.errorNoDestination)
                return
            }
            destination = URL(fileURLWithPath: path, isDirectory: true)
        }
        FileOperations.moveItems(sources, to: destination, copy: copy, completion: {})
    }

    private static func presentError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = L10n.ContextMenu.errorTitle
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
