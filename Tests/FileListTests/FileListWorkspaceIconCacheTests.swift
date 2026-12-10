import AppKit
import XCTest
@testable import FileList

final class FileListWorkspaceIconCacheTests: XCTestCase {
    override func setUp() {
        super.setUp()
        FileListWorkspaceIconCache.clearAll()
    }

    override func tearDown() {
        FileListWorkspaceIconCache.clearAll()
        super.tearDown()
    }

    func testRepeatedLookupReturnsSameInstancePathHit() {
        let path = NSHomeDirectory()
        let first = FileListWorkspaceIconCache.icon(forPath: path)
        let second = FileListWorkspaceIconCache.icon(forPath: path)
        XCTAssertTrue(first === second)
    }

    func testClearAllDropsEntries() {
        let path = NSHomeDirectory()
        _ = FileListWorkspaceIconCache.icon(forPath: path)
        FileListWorkspaceIconCache.clearAll()
        let again = FileListWorkspaceIconCache.icon(forPath: path)
        XCTAssertNotNil(again)
    }
}
