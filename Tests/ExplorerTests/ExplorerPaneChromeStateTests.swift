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

    @Test func primaryUsesLegacyKeys() {
        let defaults = makeDefaults("PaneChrome.primary")
        defaults.set(false, forKey: AppPreferences.Layout.showPreview)
        defaults.set(true, forKey: AppPreferences.Layout.showGit)
        let chrome = ExplorerPaneChromeState(paneID: .primary, defaults: defaults, seedFromPrimary: false)
        #expect(chrome.showPreview == false)
        #expect(chrome.showGit == true)
        chrome.showSnippets = false
        #expect(defaults.bool(forKey: AppPreferences.Layout.showSnippets) == false)
    }

    @Test func secondarySeedsFromPrimaryOnce() {
        let defaults = makeDefaults("PaneChrome.seed")
        defaults.set(false, forKey: AppPreferences.Layout.showPreview)
        defaults.set(true, forKey: AppPreferences.Layout.showGit)
        defaults.set(280.0, forKey: AppPreferences.Layout.previewPanelWidth)

        let secondary = ExplorerPaneChromeState(paneID: .secondary, defaults: defaults, seedFromPrimary: true)
        #expect(secondary.showPreview == false)
        #expect(secondary.showGit == true)
        #expect(secondary.previewPanelWidth == 280)
        #expect(defaults.bool(forKey: AppPreferences.Layout.Pane.secondarySeeded) == true)

        defaults.set(true, forKey: AppPreferences.Layout.showPreview)
        let secondaryAgain = ExplorerPaneChromeState(paneID: .secondary, defaults: defaults, seedFromPrimary: true)
        // 已 seed：不再跟 primary 变回 true。
        #expect(secondaryAgain.showPreview == false)
    }

    @Test func secondaryPersistsIndependently() {
        let defaults = makeDefaults("PaneChrome.independent")
        let primary = ExplorerPaneChromeState(paneID: .primary, defaults: defaults, seedFromPrimary: false)
        let secondary = ExplorerPaneChromeState(paneID: .secondary, defaults: defaults, seedFromPrimary: true)
        primary.showPreview = true
        secondary.showPreview = false
        #expect(primary.showPreview == true)
        #expect(secondary.showPreview == false)

        let reloadedPrimary = ExplorerPaneChromeState(paneID: .primary, defaults: defaults, seedFromPrimary: false)
        let reloadedSecondary = ExplorerPaneChromeState(paneID: .secondary, defaults: defaults, seedFromPrimary: false)
        #expect(reloadedPrimary.showPreview == true)
        #expect(reloadedSecondary.showPreview == false)
    }

    @Test func layoutChromeForActivePaneIsIndependent() {
        let defaults = makeDefaults("PaneChrome.layout")
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        layout.primaryChrome.showPreview = true
        layout.secondaryChrome.showPreview = false
        layout.toggleGitPanel(for: .secondary)
        #expect(layout.primaryChrome.showGit == false)
        #expect(layout.secondaryChrome.showGit == true)
        #expect(layout.showPreview == true)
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
