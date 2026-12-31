import Foundation
import Testing
@testable import Explorer

@MainActor
struct DockLayoutP0Tests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func defaultDocumentIsValid() {
        let doc = WindowDockLayout.makeDefault()
        #expect(DockLayoutValidator.isValid(doc))
        #expect(doc.trailing.hostMode == .stack)
        #expect(doc.bottom.hostMode == .tabs)
        #expect(doc.hasKind(.preview))
        #expect(doc.hasKind(.snippets))
        #expect(doc.hasKind(.output))
        #expect(!doc.hasKind(.git))
        #expect(doc.bottom.isVisible == false)
    }

    @Test func validatorRejectsTrailingColumns() {
        var doc = WindowDockLayout.makeDefault()
        doc.trailing.hostMode = .columns
        #expect(DockLayoutValidator.validate(doc).contains(.invalidTrailingHostMode(.columns)))
        let normalized = DockLayoutValidator.normalized(doc)
        #expect(normalized.trailing.hostMode == .stack)
    }

    @Test func migratesLegacyKeysOnce() {
        let defaults = makeDefaults("DockMigrate")
        defaults.set(false, forKey: AppPreferences.Layout.showPreview)
        defaults.set(true, forKey: AppPreferences.Layout.showSnippets)
        defaults.set(true, forKey: AppPreferences.Layout.showGit)
        defaults.set(280.0, forKey: AppPreferences.Layout.previewPanelWidth)
        defaults.set(true, forKey: AppPreferences.Panels.outputVisible)
        defaults.set(240.0, forKey: AppPreferences.Panels.outputHeight)

        let store = WindowDockLayoutStore(defaults: defaults)
        #expect(store.showPreview == false)
        #expect(store.showSnippets == true)
        #expect(store.showGit == true)
        #expect(store.previewPanelWidth == 280)
        #expect(store.isOutputPanelVisible == true)
        #expect(store.outputPanelHeight == 240)
        #expect(defaults.data(forKey: AppPreferences.Layout.dockLayoutV1) != nil)

        // 再开一次：读 JSON，不再依赖旧键
        defaults.set(true, forKey: AppPreferences.Layout.showPreview)
        let store2 = WindowDockLayoutStore(defaults: defaults)
        #expect(store2.showPreview == false)
    }

    @Test func chromePersistsViaDockDocumentNotLegacyKeys() {
        let defaults = makeDefaults("DockChromePersist")
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        layout.showPreview = false
        layout.showGit = true
        layout.previewPanelWidth = 300

        #expect(defaults.data(forKey: AppPreferences.Layout.dockLayoutV1) != nil)

        let restored = ExplorerWindowLayoutState(defaults: defaults)
        #expect(restored.showPreview == false)
        #expect(restored.showGit == true)
        #expect(restored.previewPanelWidth == 300)
    }

    @Test func dualPaneSharesWindowLevelTrailingChrome() {
        let defaults = makeDefaults("DockSharedChrome")
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        #expect(layout.primaryChrome === layout.secondaryChrome)

        layout.primaryChrome.showPreview = false
        #expect(layout.secondaryChrome.showPreview == false)

        layout.secondaryChrome.showGit = true
        #expect(layout.primaryChrome.showGit == true)
        #expect(layout.chrome(for: .secondary).showGit == true)
    }

    @Test func outputVisibilityRoundTripsThroughDockStore() {
        let defaults = makeDefaults("DockOutput")
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        #expect(layout.isBottomDockVisible == false)

        layout.isBottomDockVisible = true
        layout.outputPanelHeight = 333
        layout.isOutputPanelContentCollapsed = true

        let restored = ExplorerWindowLayoutState(defaults: defaults)
        #expect(restored.isBottomDockVisible == true)
        #expect(restored.outputPanelHeight == 333)
        #expect(restored.isOutputPanelContentCollapsed == true)
    }

    @Test func openWindowsDoNotLiveSyncPreviewPanelWidth() async {
        let defaults = makeDefaults("DockMultiWindowWidth")
        let windowA = ExplorerWindowLayoutState(defaults: defaults)
        let windowB = ExplorerWindowLayoutState(defaults: defaults)
        windowA.previewPanelWidth = 280
        windowB.previewPanelWidth = 280

        windowA.previewPanelWidth = 420

        // 给 RunLoop 一拍，确保即便旧通知路径仍在也不会误同步。
        await Task.yield()
        #expect(windowA.previewPanelWidth == 420)
        #expect(windowB.previewPanelWidth == 280)

        // 持久化仍 last-writer-wins，供新窗口 / 下次启动读取。
        let restored = ExplorerWindowLayoutState(defaults: defaults)
        #expect(restored.previewPanelWidth == 420)
    }
}
