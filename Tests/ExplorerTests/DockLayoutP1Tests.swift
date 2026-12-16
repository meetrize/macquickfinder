import Foundation
import Testing
@testable import Explorer

@MainActor
struct DockLayoutP1Tests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func switchStackToTabsPreservesOrderAndSelectsExpanded() {
        let defaults = makeDefaults("DockP1.tabs")
        let store = WindowDockLayoutStore(defaults: defaults)
        store.setShowGit(true)
        #expect(store.trailingHostMode == .stack)
        #expect(store.trailingOrderedKinds == [.preview, .snippets, .git])

        store.setTrailingHostMode(.tabs)
        #expect(store.trailingHostMode == .tabs)
        #expect(store.trailingOrderedKinds == [.preview, .snippets, .git])
        #expect(store.selectedTrailingKind == .preview)

        store.selectTrailingKind(.git)
        #expect(store.selectedTrailingKind == .git)

        store.setTrailingHostMode(.stack)
        #expect(store.trailingHostMode == .stack)
        #expect(store.trailingOrderedKinds == [.preview, .snippets, .git])
    }

    @Test func reorderTabsAndPersist() {
        let defaults = makeDefaults("DockP1.reorder")
        let store = WindowDockLayoutStore(defaults: defaults)
        store.setShowGit(true)
        store.setTrailingHostMode(.tabs)
        #expect(store.trailingOrderedKinds == [.preview, .snippets, .git])
        store.reorderTrailingKinds([.git, .preview, .snippets])
        #expect(store.trailingOrderedKinds == [.git, .preview, .snippets])

        let restored = WindowDockLayoutStore(defaults: defaults)
        #expect(restored.trailingHostMode == .tabs)
        #expect(restored.trailingOrderedKinds == [.git, .preview, .snippets])
    }

    @Test func addingPanelInTabsSelectsNewTab() {
        let defaults = makeDefaults("DockP1.add")
        let store = WindowDockLayoutStore(defaults: defaults)
        store.setShowPreview(true)
        store.setShowSnippets(false)
        store.setShowGit(false)
        store.setTrailingHostMode(.tabs)
        store.selectTrailingKind(.preview)
        store.setShowGit(true)
        #expect(store.trailingOrderedKinds.contains(.git))
        #expect(store.selectedTrailingKind == .git)
    }

    @Test func moveTrailingKindSwapsNeighbors() {
        let defaults = makeDefaults("DockP1.move")
        let store = WindowDockLayoutStore(defaults: defaults)
        store.setShowGit(true)
        store.setTrailingHostMode(.tabs)
        store.moveTrailingKind(.preview, offset: 1)
        #expect(store.trailingOrderedKinds == [.snippets, .preview, .git])
    }
}
