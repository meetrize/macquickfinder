import CoreGraphics
import Foundation
import Testing
@testable import Explorer

@MainActor
struct DockLayoutP3Tests {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func seedTwoBottomTabs(_ store: WindowDockLayoutStore) {
        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        _ = store.moveKind(.preview, to: .bottom)
        #expect(store.bottomOrderedKinds.count >= 2)
        #expect(store.bottomHostMode == .tabs)
    }

    @Test func splitTabsToColumnsMovesSelected() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.split"))
        seedTwoBottomTabs(store)
        store.selectBottomKind(.output)

        let result = store.splitBottomColumn(availableWidth: 800)
        #expect(result == .split)
        #expect(store.bottomHostMode == .columns)
        #expect(store.bottomColumns.count == 2)
        #expect(store.selectedKind(inColumn: store.bottomColumns[1]) == .output)
        #expect(store.kinds(inColumn: store.bottomColumns[0]).contains(.preview))
    }

    @Test func mergeColumnsFlattensLeftToRight() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.merge"))
        seedTwoBottomTabs(store)
        #expect(store.splitBottomColumn(availableWidth: 800) == .split)

        let result = store.mergeBottomColumnsToTabs()
        #expect(result == .merged)
        #expect(store.bottomHostMode == .tabs)
        #expect(store.bottomColumns.isEmpty)
        #expect(Set(store.bottomOrderedKinds) == Set([.preview, .output]))
    }

    @Test func rejectSplitWhenTooNarrow() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.narrow"))
        seedTwoBottomTabs(store)
        let result = store.splitBottomColumn(availableWidth: 200)
        #expect(result == .rejectedTooNarrow)
        #expect(store.bottomHostMode == .tabs)
    }

    @Test func rejectSplitWithoutEnoughTabs() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.oneTab"))
        _ = store.focusOrCreate(.output, defaultRegion: .bottom)
        #expect(store.bottomOrderedKinds.count == 1)
        #expect(store.splitBottomColumn(availableWidth: 800) == .rejectedNeedMoreTabs)
    }

    @Test func maxBottomColumnsClampsAndTrims() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.max"))
        seedTwoBottomTabs(store)
        store.setMaxBottomColumns(4)
        #expect(store.maxBottomColumns == 4)
        #expect(store.splitBottomColumn(availableWidth: 1200) == .split)
        // 再拆需要焦点列有 ≥2 tabs；把 preview 移回并再加 git
        _ = store.moveKind(.git, to: .bottom)
        if store.canSplitBottom(availableWidth: 1200) {
            _ = store.splitBottomColumn(availableWidth: 1200)
        }
        store.setMaxBottomColumns(2)
        #expect(store.maxBottomColumns == 2)
        if store.bottomHostMode == .columns {
            #expect(store.bottomColumns.count <= 2)
        }
    }

    @Test func canSplitRespectsMaxAndWidth() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.can"))
        seedTwoBottomTabs(store)
        #expect(store.canSplitBottom(availableWidth: 800))
        #expect(!store.canSplitBottom(availableWidth: 200))
        store.setMaxBottomColumns(2)
        #expect(store.splitBottomColumn(availableWidth: 800) == .split)
        // 已达默认上限 2 且焦点列通常只剩 1 tab
        #expect(!store.canSplitBottom(availableWidth: 800) || store.focusedBottomColumn()?.tabs.orderedIDs.count ?? 0 < 2)
    }

    @Test func appendKeepsColumnsMode() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.append"))
        seedTwoBottomTabs(store)
        #expect(store.splitBottomColumn(availableWidth: 800) == .split)
        // v0.1：Output 单实例，再 add 只聚焦，不新建
        #expect(store.addOutputInstance(in: .bottom) == .rejectedOutputLimit)
        #expect(store.bottomHostMode == .columns)
        #expect(store.outputInstanceCount() == 1)
        _ = store.moveKind(.git, to: .bottom)
        #expect(store.bottomHostMode == .columns)
        #expect(store.bottomOrderedKinds.contains(.git))
    }

    @Test func removeInstanceCollapsesEmptyColumnsToTabs() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.emptyCol"))
        seedTwoBottomTabs(store)
        #expect(store.splitBottomColumn(availableWidth: 800) == .split)
        #expect(store.bottomColumns.count == 2)

        // 关掉右列唯一标签后应塌回 tabs
        let rightColumn = store.bottomColumns[1]
        let rightID = rightColumn.tabs.orderedIDs.first!
        store.closeInstance(rightID)
        #expect(store.bottomHostMode == .tabs)
        #expect(store.bottomColumns.isEmpty)
        #expect(!store.bottomOrderedIDs.isEmpty)
    }

    @Test func columnWidthRatioAdjustsPair() {
        let store = WindowDockLayoutStore(defaults: makeDefaults("P3.ratio"))
        seedTwoBottomTabs(store)
        #expect(store.splitBottomColumn(availableWidth: 800) == .split)
        store.setBottomColumnWidthRatio(leftIndex: 0, leftRatio: 0.7)
        let columns = store.bottomColumns
        #expect(abs(columns[0].widthRatio + columns[1].widthRatio - 1.0) < 0.001)
        #expect(columns[0].widthRatio > 0.6)
    }
}
