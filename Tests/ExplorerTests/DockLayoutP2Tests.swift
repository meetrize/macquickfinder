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
        // 未点「显示终端」时，移到底部不应带上 Output。
        #expect(!store.bottomOrderedKinds.contains(.output))
        #expect(store.bottomOrderedKinds == [.preview])
    }

    @Test func movePreviewToBottomClearsDormantHiddenOutput() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.movePrevDormant"))
        // 先显示终端再隐藏底部，留下「隐藏态仍占位」的 Output（不经 normalized 清槽）。
        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        #expect(store.isInBottom(.output))
        var doc = store.document
        doc.bottom.isVisible = false
        // 直接写 document 字段会经 replaceDocument 归一化；用 move 前的隐藏态清槽逻辑：
        // 保持 tabs 含 output、isVisible=false，再 move preview。
        store.replaceDocument({
            var d = doc
            d.bottom.isVisible = false
            d.bottom.tabs = PanelTabGroup(
                orderedIDs: [DockStableInstanceID.output],
                selectedID: DockStableInstanceID.output
            )
            // 临时跳过「隐藏即清槽」：validator 不清槽，moveInstance 会清。
            return d
        }())
        // replaceDocument 会 normalized，但不会因 isVisible=false 清槽。
        #expect(store.document.bottom.isVisible == false)
        #expect(store.document.bottom.tabs?.orderedIDs.contains(DockStableInstanceID.output) == true)
        #expect(store.moveKind(.preview, to: .bottom))
        #expect(store.bottomOrderedKinds == [.preview])
        #expect(!store.isInBottom(.output))
    }

    @Test func focusOrCreatePreviewDefaultsToTrailing() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.focusPrev"))
        store.setShowPreview(false)
        #expect(store.region(of: .preview) == nil)
        let result = store.focusOrCreate(.preview, defaultRegion: .trailing)
        #expect(result == .created)
        #expect(store.isInTrailing(.preview))
    }

    @Test func secondOutputInstanceRejectedAtLimitOne() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P2.out2"))
        // makeDefault 已含 1 个 output 实例；v0.1 max=1
        #expect(store.outputInstanceCount() == 1)
        #expect(store.addOutputInstance(in: .bottom) == .rejectedOutputLimit)
        #expect(store.outputInstanceCount() == 1)
        #expect(store.hasVisibleOutput)
    }

    @Test func layoutFocusOrCreateOutputShowsBottom() {
        let layout = ExplorerWindowLayoutState(defaults: makeDefaults("P2.layoutOut"))
        _ = layout.focusOrCreatePanel(.output, defaultRegion: .bottom)
        #expect(layout.isBottomDockVisible == true)
        #expect(layout.dockStore.isInBottom(.output))
    }
}
