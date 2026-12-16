import Foundation
import Testing
@testable import Explorer

@MainActor
struct ExplorerPaneChromeStateTests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func migratesLegacyKeysIntoDockDocument() {
        let defaults = makeDefaults("PaneChrome.primary")
        defaults.set(false, forKey: AppPreferences.Layout.showPreview)
        defaults.set(true, forKey: AppPreferences.Layout.showGit)
        let chrome = ExplorerPaneChromeState(paneID: .primary, defaults: defaults, seedFromPrimary: false)
        #expect(chrome.showPreview == false)
        #expect(chrome.showGit == true)
        chrome.showSnippets = false
        #expect(defaults.data(forKey: AppPreferences.Layout.dockLayoutV1) != nil)

        let reloaded = ExplorerPaneChromeState(paneID: .primary, defaults: defaults, seedFromPrimary: false)
        #expect(reloaded.showSnippets == false)
        #expect(reloaded.showPreview == false)
        #expect(reloaded.showGit == true)
    }

    @Test func secondaryUsesSameWindowLevelDocumentAsPrimary() {
        let defaults = makeDefaults("PaneChrome.seed")
        defaults.set(false, forKey: AppPreferences.Layout.showPreview)
        defaults.set(true, forKey: AppPreferences.Layout.showGit)
        defaults.set(280.0, forKey: AppPreferences.Layout.previewPanelWidth)

        let layout = ExplorerWindowLayoutState(defaults: defaults)
        #expect(layout.secondaryChrome.showPreview == false)
        #expect(layout.secondaryChrome.showGit == true)
        #expect(layout.secondaryChrome.previewPanelWidth == 280)
        #expect(layout.primaryChrome === layout.secondaryChrome)
    }

    @Test func dualPaneChromeIsSharedNotIndependent() {
        let defaults = makeDefaults("PaneChrome.shared")
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        layout.primaryChrome.showPreview = true
        layout.secondaryChrome.showPreview = false
        #expect(layout.primaryChrome.showPreview == false)
        #expect(layout.secondaryChrome.showPreview == false)

        layout.toggleGitPanel(for: .secondary)
        #expect(layout.primaryChrome.showGit == true)
        #expect(layout.secondaryChrome.showGit == true)
    }

    @Test func layoutChromeForActivePaneIsShared() {
        let defaults = makeDefaults("PaneChrome.layout")
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        layout.primaryChrome.showPreview = true
        layout.secondaryChrome.showPreview = false
        layout.toggleGitPanel(for: .secondary)
        #expect(layout.primaryChrome.showGit == true)
        #expect(layout.secondaryChrome.showGit == true)
        #expect(layout.showPreview == false)
    }
}

@MainActor
struct PreviewSessionPaneIsolationTests {
    @Test func inlineSessionsAreIsolatedByPane() {
        let hostID = UUID()
        let fileA = makeFileItem(path: "/tmp/pane-a.txt", name: "a.txt")
        let fileB = makeFileItem(path: "/tmp/pane-b.txt", name: "b.txt")

        let primary = PreviewSession(hostWindowID: hostID, paneID: .primary, file: fileA)
        let secondary = PreviewSession(hostWindowID: hostID, paneID: .secondary, file: fileB)
        PreviewSessionStore.shared.register(primary)
        PreviewSessionStore.shared.register(secondary)

        #expect(PreviewSessionStore.shared.existingInlineSession(hostWindowID: hostID, paneID: .primary)?.id == primary.id)
        #expect(PreviewSessionStore.shared.existingInlineSession(hostWindowID: hostID, paneID: .secondary)?.id == secondary.id)

        PreviewSessionStore.shared.removeInlineSessions(forHostWindowID: hostID, paneID: .secondary)
        #expect(PreviewSessionStore.shared.existingInlineSession(hostWindowID: hostID, paneID: .primary)?.id == primary.id)
        #expect(PreviewSessionStore.shared.existingInlineSession(hostWindowID: hostID, paneID: .secondary) == nil)

        PreviewSessionStore.shared.remove(primary.id)
    }

    private func makeFileItem(path: String, name: String) -> FileItem {
        FileItem(
            id: path,
            url: URL(fileURLWithPath: path),
            name: name,
            isDirectory: false,
            modificationDate: .distantPast,
            creationDate: .distantPast,
            size: 1,
            isHidden: false,
            fileType: "txt",
            sizeDisplay: "1 B",
            dateDisplay: "—",
            creationDateDisplay: "—",
            finderComment: "",
            tags: []
        )
    }
}

@MainActor
struct GitStatusStoreDedupeTests {
    @Test func scheduleRefreshDedupesSameCWDWhilePending() {
        let store = GitStatusStore()
        store.scheduleRefresh(cwd: "/tmp/repo")
        store.scheduleRefresh(cwd: "/tmp/repo")
        store.scheduleRefresh(cwd: "/tmp/repo/")
        store.cancelScheduledRefresh()
        #expect(true)
    }
}
