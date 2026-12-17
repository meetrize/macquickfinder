import Foundation
import Testing
@testable import Explorer

@MainActor
struct DockLayoutAITests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func focusOrCreateAIDefaultsToBottom() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.focusBottom"))
        #expect(store.region(of: .ai) == nil)
        let result = store.focusOrCreate(.ai, defaultRegion: .bottom)
        #expect(result == .created)
        #expect(store.isInBottom(.ai))
        #expect(store.hasVisibleAI)
        #expect(store.document.instanceID(for: .ai) == DockStableInstanceID.ai)
    }

    @Test func aiIsSingletonFocusDoesNotDuplicate() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.singleton"))
        #expect(store.focusOrCreate(.ai, defaultRegion: .bottom) == .created)
        #expect(store.focusOrCreate(.ai, defaultRegion: .bottom) == .focused)
        let count = store.document.instances.values.filter { $0.kind == .ai }.count
        #expect(count == 1)
    }

    @Test func moveAIToTrailingKeepsStackMode() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.moveTrail"))
        #expect(store.trailingHostMode == .stack)
        _ = store.focusOrCreate(.ai, defaultRegion: .bottom)
        #expect(store.moveKind(.ai, to: .trailing))
        #expect(store.isInTrailing(.ai))
        #expect(store.trailingHostMode == .stack)
        #expect(store.trailingOrderedKinds.contains(.ai))
        #expect(store.moveKind(.ai, to: .bottom))
        #expect(store.isInBottom(.ai))
    }

    @Test func tabsToStackPreservesPreviewThenAIOrder() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.tabsStackOrder"))
        store.setShowSnippets(false)
        store.setShowGit(false)
        store.setTrailingHostMode(.tabs)
        #expect(store.trailingOrderedKinds == [.preview])
        _ = store.focusOrCreate(.ai, defaultRegion: .trailing)
        #expect(store.trailingHostMode == .tabs)
        let orderBefore = store.trailingOrderedKinds
        #expect(orderBefore == [.preview, .ai])
        store.setTrailingHostMode(.stack)
        #expect(store.trailingHostMode == .stack)
        #expect(store.trailingOrderedKinds == [.preview, .ai])
        #expect(store.trailingOrderedKinds == orderBefore)
    }

    @Test func reorderTrailingAIAbovePreviewSurvivesStackMode() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.reorderStack"))
        store.setShowSnippets(false)
        store.setShowGit(false)
        store.setTrailingHostMode(.tabs)
        _ = store.focusOrCreate(.ai, defaultRegion: .trailing)
        let previewID = store.document.instanceID(for: .preview)!
        let aiID = store.document.instanceID(for: .ai)!
        store.reorderTrailing(orderedIDs: [aiID, previewID])
        #expect(store.trailingOrderedKinds == [.ai, .preview])
        store.setTrailingHostMode(.stack)
        #expect(store.trailingOrderedKinds == [.ai, .preview])
    }

    @Test func aiPreferredHeightPointsPersistInStack() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.heightPersist"))
        store.setShowSnippets(false)
        store.setShowGit(false)
        _ = store.focusOrCreate(.ai, defaultRegion: .trailing)
        store.setTrailingHostMode(.stack)
        #expect(store.preferredHeightPoints(for: .ai) == nil)
        store.setPreferredHeightPoints(280, for: .ai)
        #expect(store.preferredHeightPoints(for: .ai) == 280)
        #expect(store.trailingHostMode == .stack)
        #expect(store.trailingOrderedKinds.contains(.ai))
    }

    @Test func aiContentCollapsedPersistsInStack() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.collapse"))
        store.setShowSnippets(false)
        store.setShowGit(false)
        _ = store.focusOrCreate(.ai, defaultRegion: .trailing)
        store.setTrailingHostMode(.stack)
        #expect(!store.isAIContentCollapsed)
        store.setAIContentCollapsed(true)
        #expect(store.isAIContentCollapsed)
        store.setAIContentCollapsed(false)
        #expect(!store.isAIContentCollapsed)
    }

    @Test func aiAloneOnTrailingKeepsRightPanelVisible() {
        let layout = ExplorerWindowLayoutState(defaults: makeDefaults("AI.trailAlone"))
        layout.showPreview = false
        layout.showSnippets = false
        layout.showGit = false
        layout.setRightPanelMode(.auto)
        _ = layout.dockStore.focusOrCreate(.ai, defaultRegion: .bottom)
        #expect(layout.dockStore.moveKind(.ai, to: .trailing))
        #expect(layout.primaryChrome.trailingOrderedKinds == [.ai])
        #expect(
            layout.primaryChrome.isRightPanelEffectivelyVisible(
                hasSelection: false,
                rightPanelMode: .auto
            )
        )
    }

    @Test func closeAIRemovesInstance() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.close"))
        _ = store.focusOrCreate(.ai, defaultRegion: .bottom)
        store.closeKind(.ai)
        #expect(store.region(of: .ai) == nil)
        #expect(!store.document.hasKind(.ai))
        #expect(!store.hasVisibleAI)
    }

    @Test func layoutToggleAIPanelShowsAndHidesBottom() {
        let layout = ExplorerWindowLayoutState(defaults: makeDefaults("AI.layoutToggle"))
        #expect(!layout.hasVisibleAI)
        layout.toggleAIPanel()
        #expect(layout.hasVisibleAI)
        #expect(layout.isBottomDockVisible)
        #expect(layout.dockStore.isInBottom(.ai))
        #expect(layout.dockStore.bottomOrderedKinds == [.ai])
        layout.toggleAIPanel()
        #expect(!layout.hasVisibleAI)
        #expect(!layout.isBottomDockVisible)
        #expect(layout.dockStore.bottomOrderedKinds.isEmpty)
        #expect(!layout.dockStore.hasVisibleOutput)
    }

    @Test func toggleAIDoesNotResurrectDormantOutput() {
        let layout = ExplorerWindowLayoutState(defaults: makeDefaults("AI.noDormantOut"))
        _ = layout.focusOrCreatePanel(.output, defaultRegion: .bottom)
        #expect(layout.hasVisibleOutput)
        // 模拟旧路径：只藏底栏、终端仍占宿主槽。
        var doc = layout.dockStore.document
        doc.bottom.isVisible = false
        layout.dockStore.replaceDocument(doc)
        #expect(!layout.dockStore.isBottomDockVisible)
        #expect(layout.dockStore.document.bottom.tabs?.orderedIDs.contains(DockStableInstanceID.output) == true)

        layout.toggleAIPanel()
        #expect(layout.hasVisibleAI)
        #expect(layout.dockStore.bottomOrderedKinds == [.ai])
        #expect(!layout.dockStore.bottomOrderedKinds.contains(.output))

        layout.toggleAIPanel()
        #expect(!layout.hasVisibleAI)
        #expect(!layout.isBottomDockVisible)
        #expect(layout.dockStore.bottomOrderedKinds.isEmpty)
    }

    @Test func toggleAIReopensLastRegion() {
        let layout = ExplorerWindowLayoutState(defaults: makeDefaults("AI.lastRegion"))
        layout.toggleAIPanel()
        #expect(layout.dockStore.isInBottom(.ai))
        #expect(layout.dockStore.moveKind(.ai, to: .trailing))
        #expect(layout.dockStore.isInTrailing(.ai))
        layout.toggleAIPanel()
        #expect(!layout.hasVisibleAI)
        #expect(layout.dockStore.document.preferredRegion(for: .ai) == .trailing)

        layout.toggleAIPanel()
        #expect(layout.hasVisibleAI)
        #expect(layout.dockStore.isInTrailing(.ai))
        #expect(!layout.dockStore.isInBottom(.ai))
    }

    @Test func openingPreviewPreservesTrailingAITab() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.previewKeepsAI"))
        store.setShowPreview(false)
        store.setShowSnippets(false)
        store.setShowGit(false)
        _ = store.focusOrCreate(.ai, defaultRegion: .trailing)
        #expect(store.trailingOrderedKinds == [.ai])
        store.setShowPreview(true)
        #expect(store.trailingOrderedKinds.contains(.ai))
        #expect(store.trailingOrderedKinds.contains(.preview))
        #expect(store.isInTrailing(.ai))
    }

    @Test func oldLayoutWithoutAIStillLoads() {
        let defaults = makeDefaults("AI.legacy")
        let store = WindowDockLayoutStore(defaults: defaults)
        #expect(!store.document.hasKind(.ai))
        #expect(DockLayoutValidator.validate(store.document).isEmpty)
    }
}
