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

    @Test func moveAIToTrailingForcesTabs() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("AI.moveTrail"))
        _ = store.focusOrCreate(.ai, defaultRegion: .bottom)
        #expect(store.moveKind(.ai, to: .trailing))
        #expect(store.isInTrailing(.ai))
        #expect(store.trailingHostMode == .tabs)
        #expect(store.moveKind(.ai, to: .bottom))
        #expect(store.isInBottom(.ai))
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
        layout.toggleAIPanel()
        #expect(!layout.hasVisibleAI)
    }

    @Test func oldLayoutWithoutAIStillLoads() {
        let defaults = makeDefaults("AI.legacy")
        let store = WindowDockLayoutStore(defaults: defaults)
        #expect(!store.document.hasKind(.ai))
        #expect(DockLayoutValidator.validate(store.document).isEmpty)
    }
}
