import XCTest
@testable import Explorer

@MainActor
final class DualPaneLayoutStateTests: XCTestCase {
    func testDualPanePreferencesRoundTrip() {
        let suiteName = "DualPaneLayoutStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let layout = ExplorerWindowLayoutState(defaults: defaults)
        XCTAssertFalse(layout.isDualPaneEnabled)
        XCTAssertEqual(layout.dualPaneSplitRatio, 0.5, accuracy: 0.001)

        layout.isDualPaneEnabled = true
        layout.dualPaneSplitRatio = 0.35
        layout.dualPaneSecondaryPath = "/Volumes/Test"

        let restored = ExplorerWindowLayoutState(defaults: defaults)
        XCTAssertTrue(restored.isDualPaneEnabled)
        XCTAssertEqual(restored.dualPaneSplitRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(restored.dualPaneSecondaryPath, "/Volumes/Test")
    }

    func testEqualizeDualPaneSplit() {
        let suiteName = "DualPaneEqualize.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let layout = ExplorerWindowLayoutState(defaults: defaults)
        layout.dualPaneSplitRatio = 0.7
        layout.equalizeDualPaneSplit()
        XCTAssertEqual(layout.dualPaneSplitRatio, 0.5, accuracy: 0.001)
    }
}
