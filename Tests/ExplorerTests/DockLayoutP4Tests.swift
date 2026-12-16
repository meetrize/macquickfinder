import Foundation
import Testing
@testable import Explorer

@MainActor
struct DockLayoutP4Tests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func seedBottomPreviewAndOutput(_ store: WindowDockLayoutStore) {
        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        _ = store.moveKind(.preview, to: .bottom)
    }

    @Test func payloadRoundTrip() {
        let id = DockStableInstanceID.preview
        let payload = DockPanelDragPayload(instanceID: id, kind: .preview)
        let parsed = DockPanelDragPayload.parse(payload.pasteboardString)
        #expect(parsed?.instanceID == id)
        #expect(parsed?.kind == .preview)
    }

    @Test func payloadParsesLegacyKindString() {
        let parsed = DockPanelDragPayload.parse("git")
        #expect(parsed?.kind == .git)
        #expect(parsed?.instanceID == DockStableInstanceID.git)
    }

    @Test func resolverReordersTrailingTabs() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.reordT"))
        store.setTrailingHostMode(.tabs)
        let ids = store.trailingOrderedIDs
        #expect(ids.count >= 2)
        let dragging = DockPanelDragPayload(
            instanceID: ids[0],
            kind: store.document.instance(for: ids[0])!.kind
        )
        let resolution = store.resolveDockDrop(
            dragging: dragging,
            target: .trailingTab(before: ids[1])
        )
        // 把第一个插到第二个之前：若已在其前则为 sameSlot 或保持
        if case .reject(.sameSlot) = resolution {
            // 已在正确位置
        } else {
            #expect(store.applyDockDrop(resolution))
        }
    }

    @Test func resolverMovesBottomToTrailing() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.moveTT"))
        seedBottomPreviewAndOutput(store)
        let previewID = DockStableInstanceID.preview
        #expect(store.isInBottom(.preview))
        let payload = DockPanelDragPayload(instanceID: previewID, kind: .preview)
        let resolution = store.resolveDockDrop(dragging: payload, target: .trailingRegion)
        #expect(store.applyDockDrop(resolution))
        #expect(store.isInTrailing(.preview))
        #expect(!store.isInBottom(.preview))
    }

    @Test func resolverMovesTrailingToBottom() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.moveTB"))
        #expect(store.isInTrailing(.snippets))
        let id = DockStableInstanceID.snippets
        let payload = DockPanelDragPayload(instanceID: id, kind: .snippets)
        let resolution = store.resolveDockDrop(dragging: payload, target: .bottomRegion(columnID: nil))
        #expect(store.applyDockDrop(resolution))
        #expect(store.isInBottom(.snippets))
        #expect(!store.isInTrailing(.snippets))
    }

    @Test func outputToTrailingSnapsToTabs() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.outSnap"))
        store.setTrailingHostMode(.stack)
        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        let id = DockStableInstanceID.output
        let payload = DockPanelDragPayload(instanceID: id, kind: .output)
        let resolution = store.resolveDockDrop(dragging: payload, target: .trailingRegion)
        if case .snap(_, .outputForcesTrailingTabs) = resolution {
            #expect(store.applyDockDrop(resolution))
            #expect(store.trailingHostMode == .tabs)
            #expect(store.isInTrailing(.output))
        } else if case .accept = resolution {
            #expect(store.applyDockDrop(resolution))
            #expect(store.trailingHostMode == .tabs)
        } else {
            Issue.record("Expected snap or accept for Output → trailing")
        }
    }

    @Test func reorderBottomTabsViaDropAction() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.reordB"))
        seedBottomPreviewAndOutput(store)
        let ids = store.document.bottom.tabs?.orderedIDs ?? []
        #expect(ids.count >= 2)
        let reversed = Array(ids.reversed())
        store.reorderBottom(orderedIDs: reversed)
        #expect(store.document.bottom.tabs?.orderedIDs == reversed)
    }

    @Test func insertBeforeOnCrossRegionMove() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.insert"))
        store.setTrailingHostMode(.tabs)
        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        let trailingFirst = store.trailingOrderedIDs.first
        let outputID = DockStableInstanceID.output
        #expect(store.moveInstance(outputID, to: .trailing, before: trailingFirst))
        #expect(store.trailingOrderedIDs.first == outputID)
        #expect(store.trailingHostMode == .tabs)
    }

    @Test func rejectSameSlotOnRegionDrop() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P4.same"))
        seedBottomPreviewAndOutput(store)
        let id = store.document.bottom.tabs?.orderedIDs.first!
        let kind = store.document.instance(for: id!)!.kind
        let payload = DockPanelDragPayload(instanceID: id!, kind: kind)
        let resolution = store.resolveDockDrop(
            dragging: payload,
            target: .bottomRegion(columnID: nil)
        )
        #expect(resolution == .reject(.sameSlot))
        #expect(!store.applyDockDrop(resolution))
    }
}
