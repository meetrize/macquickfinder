import XCTest
@testable import Explorer

@MainActor
final class SingleWindowModeDecisionTests: XCTestCase {
    func testNoAnchorCreatesBrowserWindow() {
        XCTAssertEqual(
            ExternalFolderOpenCenter.singleWindowOpenDecision(
                hasBrowserAnchor: false,
                sameDirectoryWindowExists: false
            ),
            .createBrowserWindow
        )
    }

    func testSameDirectoryWindowReuses() {
        XCTAssertEqual(
            ExternalFolderOpenCenter.singleWindowOpenDecision(
                hasBrowserAnchor: true,
                sameDirectoryWindowExists: true
            ),
            .reuseSameDirectoryWindow
        )
    }

    func testDifferentDirectoryNavigatesInPlace() {
        XCTAssertEqual(
            ExternalFolderOpenCenter.singleWindowOpenDecision(
                hasBrowserAnchor: true,
                sameDirectoryWindowExists: false
            ),
            .navigateInPlaceOnFrontWindow
        )
    }

    /// 回归：有浏览锚点时不得因「选中壳」而落到 createBrowserWindow。
    func testHasAnchorAlwaysPrefersInPlaceOrReuse() {
        XCTAssertNotEqual(
            ExternalFolderOpenCenter.singleWindowOpenDecision(
                hasBrowserAnchor: true,
                sameDirectoryWindowExists: false
            ),
            .createBrowserWindow
        )
    }
}

@MainActor
final class SingleWindowModeOpenCenterTests: XCTestCase {
    override func setUp() {
        super.setUp()
        ExternalFolderOpenCenter.shared.resetForTesting()
        UserDefaults.standard.removeObject(forKey: AppPreferences.General.singleWindowMode)
    }

    override func tearDown() {
        ExternalFolderOpenCenter.shared.resetForTesting()
        UserDefaults.standard.removeObject(forKey: AppPreferences.General.singleWindowMode)
        super.tearDown()
    }

    func testPreferenceDefaultsToDisabled() {
        XCTAssertFalse(ExternalFolderOpenCenter.isSingleWindowModeEnabled)
    }

    func testPreferenceReadsEnabled() {
        UserDefaults.standard.set(true, forKey: AppPreferences.General.singleWindowMode)
        XCTAssertTrue(ExternalFolderOpenCenter.isSingleWindowModeEnabled)
    }

    func testSingleWindowWarmWithoutAnchorStillOpensFolderWindow() {
        let center = ExternalFolderOpenCenter.shared
        center.markSessionEstablished()
        UserDefaults.standard.set(true, forKey: AppPreferences.General.singleWindowMode)

        var openedDirectory: String?
        var openCount = 0
        center.setOpenFolderWindowHandler { request in
            openedDirectory = request.directoryPath
            openCount += 1
        }

        center.requestOpen(urls: [URL(fileURLWithPath: "/tmp/single-window-reveal.png")])

        XCTAssertEqual(openedDirectory, "/tmp")
        XCTAssertEqual(openCount, 1)
        XCTAssertNil(center.targetRequest)
        XCTAssertNil(center.consumePendingRequest())
    }

    func testDisabledModeWarmWithoutAnchorOpensNewWindowViaFallback() {
        let center = ExternalFolderOpenCenter.shared
        center.markSessionEstablished()
        UserDefaults.standard.set(false, forKey: AppPreferences.General.singleWindowMode)

        var openedDirectory: String?
        var selectionPath: String?
        center.setOpenFolderWindowHandler { request in
            openedDirectory = request.directoryPath
            selectionPath = request.selectionPath
        }

        center.requestOpen(urls: [URL(fileURLWithPath: "/tmp/multi-window-reveal.png")])

        XCTAssertEqual(openedDirectory, "/tmp")
        XCTAssertEqual(selectionPath, "/tmp/multi-window-reveal.png")
        XCTAssertNil(center.consumePendingRequest())
    }

    func testWarmDefaultIsNewWindowNotNavigateInPlace() {
        XCTAssertFalse(ExternalFolderOpenCenter.isSingleWindowModeEnabled)
        XCTAssertEqual(
            ExternalFolderOpenCenter.singleWindowOpenDecision(
                hasBrowserAnchor: true,
                sameDirectoryWindowExists: false
            ),
            .navigateInPlaceOnFrontWindow
        )
        // 默认关闭 singleWindowMode 时温启动走新窗口，而非上面的原地跳转决策。
        XCTAssertFalse(ExternalFolderOpenCenter.isSingleWindowModeEnabled)
    }
}
