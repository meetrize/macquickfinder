import Foundation
import SwiftUI
import AppKit
import FileList

@MainActor
final class FilePropertiesWindowViewModel: ObservableObject {
    enum SaveState: Equatable {
        case idle
        case pending
        case saving
        case success
        case error(String)
    }

    let items: [FileItem]

    let isMixedTags: Bool
    @Published private(set) var isMixedComment: Bool

    @Published var tags: [String]
    @Published var comment: String

    @Published var saveState: SaveState = .idle
    @Published var saveMessage: String = L10n.Properties.Status.autoSaveHint
    @Published private(set) var pathCopiedFlash = false

    var displayName: String {
        guard let first = primaryItem else { return L10n.Properties.windowTitle }
        if items.count == 1 { return first.name }
        return L10n.Properties.selectedCount(items.count)
    }

    var pathSummary: String {
        guard let first = primaryItem else { return "" }
        if items.count == 1 {
            return first.url.path
        }
        return first.url.deletingLastPathComponent().path
    }

    var copyablePath: String {
        guard let first = primaryItem else { return "" }
        if items.count == 1 { return first.url.path }
        return first.url.deletingLastPathComponent().path
    }

    var primaryItem: FileItem? { items.first }

    var isMultiSelect: Bool { items.count > 1 }

    private var didEditTags = false
    private var didEditComment = false
    private var lastSavedComment: String
    private var commentPending = false
    private var lastFailedAction: FailedAction?
    private var commentSaveTask: Task<Void, Never>?
    private var successResetTask: Task<Void, Never>?

    private enum FailedAction {
        case tags
        case comment(String)
    }

    init(items: [FileItem]) {
        self.items = items
        self.tags = items.first?.tags ?? []
        let initialComment = items.first?.finderComment ?? ""
        self.comment = initialComment
        self.lastSavedComment = initialComment

        if let firstTags = items.first?.tags {
            self.isMixedTags = items.contains { $0.tags != firstTags }
        } else {
            self.isMixedTags = false
        }

        let firstComment = items.first?.finderComment ?? ""
        self.isMixedComment = items.contains { $0.finderComment != firstComment } && items.count > 1

        if items.contains(where: { $0.finderComment.isEmpty }) {
            Task { await self.loadFinderCommentsIfNeeded() }
        }
    }

    private func loadFinderCommentsIfNeeded() async {
        let urls = items.map(\.url)
        let comments = await FinderCommentEnricher.loadComments(for: urls)
        guard !comments.isEmpty else { return }
        let resolved = items.map { comments[$0.id] ?? $0.finderComment }
        guard let first = resolved.first else { return }
        // 用户已开始编辑时不覆盖。
        guard !didEditComment else { return }
        comment = first
        lastSavedComment = first
        isMixedComment = resolved.contains { $0 != first } && resolved.count > 1
    }

    func tagTintColor(for tag: String) -> Color {
        let palette: [Color] = [
            .red, .orange, .yellow, .green, .mint, .teal, .blue, .indigo, .purple, .pink
        ]
        let idx = abs(tag.hashValue) % palette.count
        return palette[idx]
    }

    func removeTag(_ tag: String) {
        guard !tag.isEmpty else { return }
        guard let index = tags.firstIndex(of: tag) else { return }
        tags.remove(at: index)
        didEditTags = true
        saveTagsNow()
    }

    func addTag(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        guard !tags.contains(cleaned) else { return }
        tags.append(cleaned)
        didEditTags = true
        saveTagsNow()
    }

    /// 支持逗号分隔一次添加多个标签。
    func addTagsFromInput(_ raw: String) -> String {
        var remainder = raw
        while let comma = remainder.firstIndex(of: ",") {
            let piece = String(remainder[..<comma])
            addTag(piece)
            remainder = String(remainder[remainder.index(after: comma)...])
        }
        return remainder
    }

    func renameTag(from old: String, to rawNew: String) {
        let cleaned = rawNew.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        guard let index = tags.firstIndex(of: old) else { return }
        if cleaned == old { return }
        if tags.contains(cleaned) {
            // 目标名已存在：删除旧名即可。
            tags.remove(at: index)
        } else {
            tags[index] = cleaned
        }
        didEditTags = true
        saveTagsNow()
    }

    func didChangeCommentFromUser() {
        didEditComment = true
        scheduleCommentSave()
    }

    func retryLastFailedSave() {
        switch lastFailedAction {
        case .tags:
            saveTagsNow()
        case .comment(let snapshot):
            Task { await persistComment(snapshot) }
        case .none:
            break
        }
    }

    func copyPathToPasteboard() {
        let path = copyablePath
        guard !path.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        pathCopiedFlash = true
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            pathCopiedFlash = false
        }
    }

    func revealInFinder() {
        let urls = items.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// 关窗前取消防抖并立即写盘。
    func flushPendingSaves() {
        commentSaveTask?.cancel()
        commentSaveTask = nil
        guard didEditComment, commentPending || comment != lastSavedComment else { return }
        let snapshot = comment
        commentPending = false
        let urls = items.map(\.url)
        do {
            for url in urls {
                try FinderMetadataWriter.setFinderComment(for: url, comment: snapshot)
            }
            lastSavedComment = snapshot
            lastFailedAction = nil
            notifyListMetadataPatched(comment: snapshot, tags: nil)
        } catch {
            lastFailedAction = .comment(snapshot)
        }
    }

    private func saveTagsNow() {
        guard didEditTags else { return }
        let urls = items.map(\.url)
        let tagsToSave = tags

        applySavingState()

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    for url in urls {
                        try FinderMetadataWriter.setTags(for: url, tags: tagsToSave)
                    }
                }.value

                lastFailedAction = nil
                applySuccessState(message: L10n.Properties.Status.saved)
                notifyListMetadataPatched(comment: nil, tags: tagsToSave)
            } catch {
                lastFailedAction = .tags
                applyErrorState()
            }
        }
    }

    private func scheduleCommentSave() {
        guard didEditComment else { return }
        let snapshot = comment
        commentPending = true

        saveState = .pending
        saveMessage = L10n.Properties.Status.pending

        commentSaveTask?.cancel()
        commentSaveTask = Task {
            do {
                try await Task.sleep(nanoseconds: 600_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await persistComment(snapshot)
        }
    }

    private func persistComment(_ snapshot: String) async {
        let urls = items.map(\.url)
        applySavingState()

        do {
            try await Task.detached(priority: .userInitiated) {
                for url in urls {
                    try FinderMetadataWriter.setFinderComment(for: url, comment: snapshot)
                }
            }.value

            lastSavedComment = snapshot
            commentPending = false
            lastFailedAction = nil
            let cleared = snapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            applySuccessState(
                message: cleared
                    ? L10n.Properties.Status.commentCleared
                    : L10n.Properties.Status.saved
            )
            notifyListMetadataPatched(comment: snapshot, tags: nil)
        } catch {
            lastFailedAction = .comment(snapshot)
            applyErrorState()
        }
    }

    private func applySavingState() {
        successResetTask?.cancel()
        saveState = .saving
        saveMessage = L10n.Properties.Status.saving
    }

    private func applySuccessState(message: String) {
        saveState = .success
        saveMessage = message
        successResetTask?.cancel()
        successResetTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            if case .success = saveState {
                saveState = .idle
                saveMessage = L10n.Properties.Status.autoSaveHint
            }
        }
    }

    private func applyErrorState() {
        successResetTask?.cancel()
        saveState = .error(L10n.Properties.Status.saveFailed)
        saveMessage = L10n.Properties.Status.saveFailed
    }

    private func notifyListMetadataPatched(comment: String?, tags: [String]?) {
        let urls = items.map(\.url)
        for url in urls {
            if let comment {
                FinderMetadataStickyStore.rememberComment(path: url.path, comment: comment)
            }
            if let tags {
                FinderMetadataStickyStore.rememberTags(path: url.path, tags: tags)
            }
        }
        DirectoryListingItemRefreshCenter.notifyMetadataPatched(
            urls: urls,
            comment: comment,
            tags: tags
        )
        // 属性窗为 key 时浏览列表 update 会被挂起；直接补丁 AppKit 表格，保证注释/标签列即时可见。
        let tagsDisplay = tags?.joined(separator: ", ")
        for url in urls {
            FileListFocusRegistry.forEachTable { table in
                _ = table.patchFinderMetadata(
                    path: url.path,
                    comment: comment,
                    tagsDisplay: tagsDisplay
                )
            }
        }
    }
}
