import Foundation
import Testing
@testable import Explorer

@MainActor
struct DockLayoutP2Tests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func moveOutputToTrailingAndBack() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.moveOut"))
        #expect(store.isBottomDockVisible == false)
        #expect(store.focusOrCreate(.output, defaultRegion: .bottom) == .focused
            || store.focusOrCreate(.output, defaultRegion: .bottom) == .created
            || store.hasVisibleOutput)

        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        #expect(store.isInBottom(.output))
        #expect(store.moveKind(.output, to: .trailing))
        #expect(store.isInTrailing(.output))
        #expect(store.trailingHostMode == .tabs)
        #expect(store.moveKind(.output, to: .bottom))
        #expect(store.isInBottom(.output))
    }

    @Test func movePreviewToBottom() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.movePrev"))
        #expect(store.isInTrailing(.preview))
        #expect(store.moveKind(.preview, to: .bottom))
        #expect(store.isInBottom(.preview))
        #expect(!store.isInTrailing(.preview))
        #expect(store.bottomOrderedKinds.contains(.preview))
    }

    @Test func focusOrCreatePreviewDefaultsToTrailing() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.focusPrev"))
        store.setShowPreview(false)
        #expect(store.region(of: .preview) == nil)
        let result = store.focusOrCreate(.preview, defaultRegion: .trailing)
        #expect(result == .created)
        #expect(store.isInTrailing(.preview))
    }

    @Test func secondOutputInstanceLimit() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.out2"))
        // makeDefault 已含 1 个 output 实例
        #expect(store.outputInstanceCount() == 1)
        #expect(store.addOutputInstance(in: .bottom) == .created)
        #expect(store.outputInstanceCount() == 2)
        #expect(store.addOutputInstance(in: .bottom) == .rejectedOutputLimit)
        #expect(store.outputInstanceCount() == 2)
    }

    @Test func layoutFocusOrCreateOutputShowsBottom() {
        let layout = ExplorerWindowLayoutState(defaults: makeDefaults("P2.layoutOut"))
        _ = layout.focusOrCreatePanel(.output, defaultRegion: .bottom)
        #expect(layout.isOutputPanelVisible == true)
        #expect(layout.dockStore.isInBottom(.output))
    }
}
