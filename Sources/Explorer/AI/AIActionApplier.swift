import AppKit
import Foundation

@MainActor
enum AIActionApplier {
    static func apply(
        _ suggestions: [AIFileActionSuggestion],
        cwd: String,
        requireApproval: Bool = true
    ) -> [AIFileActionSuggestion] {
        let selected = suggestions.filter { $0.selected && $0.status == .pending }
        guard !selected.isEmpty else { return suggestions }

        let needsConfirm = requireApproval || selected.contains(where: \.isDestructive)
        if needsConfirm {
            if selected.contains(where: \.isDestructive) {
                let ok = DestructiveActionConfirmer.confirmDestructiveSnippet(
                    title: L10n.AI.Actions.confirmTitle,
                    message: L10n.AI.Actions.confirmMessage(selected.count)
                )
                guard ok else { return markSelectedSkipped(suggestions) }
            } else {
                let alert = NSAlert()
                alert.messageText = L10n.AI.Actions.confirmTitle
                alert.informativeText = L10n.AI.Actions.confirmMessage(selected.count)
                alert.alertStyle = .informational
                alert.addButton(withTitle: L10n.Action.ok)
                alert.addButton(withTitle: L10n.Action.cancel)
                guard alert.runModal() == .alertFirstButtonReturn else {
                    return markSelectedSkipped(suggestions)
                }
            }
        }

        return suggestions.map { item in
            guard item.selected, item.status == .pending else { return item }
            var next = item
            do {
                try perform(item, cwd: cwd)
                next.status = .applied
            } catch {
                next.status = .failed(error.localizedDescription)
            }
            return next
        }
    }

    private static func markSelectedSkipped(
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

    private static func perform(_ item: AIFileActionSuggestion, cwd: String) throws {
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
        case .mkdir:
            let path = resolve(item.path ?? item.to, cwd: cwd)
            guard !path.isEmpty else { throw ApplyError.invalidPaths }
            try fm.createDirectory(
                at: URL(fileURLWithPath: path),
                withIntermediateDirectories: true
            )
        case .write:
            let path = resolve(item.path ?? item.to, cwd: cwd)
            guard !path.isEmpty else { throw ApplyError.invalidPaths }
            let url = URL(fileURLWithPath: path)
            let parent = url.deletingLastPathComponent()
            if !fm.fileExists(atPath: parent.path) {
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            if fm.fileExists(atPath: path) {
                let alert = NSAlert()
                alert.messageText = L10n.AI.Actions.overwriteTitle
                alert.informativeText = L10n.AI.Actions.overwriteMessage(url.lastPathComponent)
                alert.alertStyle = .warning
                alert.addButton(withTitle: L10n.AI.Actions.overwriteConfirm)
                alert.addButton(withTitle: L10n.Action.cancel)
                guard alert.runModal() == .alertFirstButtonReturn else {
                    throw ApplyError.cancelled
                }
            }
            let body = item.content ?? ""
            guard let data = body.data(using: .utf8) else { throw ApplyError.invalidPaths }
            try data.write(to: url, options: [.atomic])
        case .delete:
            let path = resolve(item.path ?? item.from, cwd: cwd)
            guard !path.isEmpty else { throw ApplyError.invalidPaths }
            try fm.trashItem(
                at: URL(fileURLWithPath: path),
                resultingItemURL: nil
            )
        case .unknown:
            throw ApplyError.unsupported
        }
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

    private enum ApplyError: LocalizedError {
        case invalidPaths
        case unsupported
        case cancelled

        var errorDescription: String? {
            switch self {
            case .invalidPaths: return L10n.AI.Actions.invalidPaths
            case .unsupported: return L10n.AI.Actions.unsupportedOp
            case .cancelled: return L10n.AI.Actions.statusSkipped
            }
        }
    }
}
