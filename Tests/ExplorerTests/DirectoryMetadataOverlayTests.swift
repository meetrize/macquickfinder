import XCTest
@testable import Explorer
import FileList

@MainActor
final class DirectoryMetadataOverlayTests: XCTestCase {
    func testBeginSessionPreservesStickySizesAndResetsCounts() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 1)
        overlay.apply(path: "/tmp/a", result: .complete(100), generation: 1)
        overlay.apply(path: "/tmp/b", count: 3, generation: 1)

        overlay.beginSession(generation: 2)

        XCTAssertEqual(
            overlay.sizeDisplay(for: "/tmp/a").sortableSize,
            100,
            "文件夹大小应跨会话粘性保留，删除/刷新/进出目录后仍显示上次结果"
        )
        XCTAssertEqual(overlay.countDisplay(for: "/tmp/b"), .unknown)
        XCTAssertEqual(overlay.countRevision, 0)
    }

    func testBeginSizeSessionPreservesSizesAndCounts() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 10)
        overlay.apply(path: "/tmp/dir", result: .complete(200), generation: 10)
        overlay.apply(path: "/tmp/dir", count: 5, generation: 10)

        overlay.beginSizeSession(generation: 11)
        overlay.apply(path: "/tmp/dir", count: 7, generation: 10)

        XCTAssertEqual(overlay.sizeDisplay(for: "/tmp/dir").sortableSize, 200)
        XCTAssertEqual(overlay.countDisplay(for: "/tmp/dir").count, 5)
    }

    func testSizeDisplayFormatsLowerBound() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 20)
        overlay.apply(path: "/tmp/lb", result: .lowerBound(1024), generation: 20)

        let display = overlay.sizeDisplay(for: "/tmp/lb")
        XCTAssertEqual(display.sortableSize, 1024)
        XCTAssertTrue(display.text.hasPrefix("≥"))
    }

    func testRemoveSizesDoesNotClearCountsOrSiblingSizes() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 30)
        overlay.apply(path: "/tmp/x", result: .complete(50), generation: 30)
        overlay.apply(path: "/tmp/y", result: .complete(80), generation: 30)
        overlay.apply(path: "/tmp/x", count: 2, generation: 30)

        overlay.removeSizes(paths: ["/tmp/x"])

        XCTAssertEqual(overlay.sizeDisplay(for: "/tmp/x"), .unknown)
        XCTAssertEqual(overlay.sizeDisplay(for: "/tmp/y").sortableSize, 80)
        XCTAssertEqual(overlay.countDisplay(for: "/tmp/x").count, 2)
    }

    func testStaleGenerationApplyIsIgnored() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 40)
        // 清掉可能残留的粘性值，便于断言
        overlay.removeSizes(paths: ["/tmp/stale"])
        overlay.apply(path: "/tmp/stale", result: .complete(99), generation: 39)

        XCTAssertEqual(overlay.sizeDisplay(for: "/tmp/stale"), .unknown)
    }

    func testStickySizeTrimRespectsMaxEntries() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 50)
        let prefix = "/tmp/sticky-trim-\(UUID().uuidString)"
        let limit = DirectoryMetadataOverlay.maxStickySizeEntries
        var paths: [String] = []
        for index in 0..<(limit + 3) {
            let path = "\(prefix)/\(index)"
            paths.append(path)
            overlay.apply(path: path, result: .complete(Int64(index)), generation: 50)
        }

        XCTAssertEqual(overlay.sizeDisplay(for: paths[0]), .unknown)
        XCTAssertEqual(overlay.sizeDisplay(for: paths[1]), .unknown)
        XCTAssertEqual(overlay.sizeDisplay(for: paths[2]), .unknown)
        XCTAssertEqual(overlay.sizeDisplay(for: paths[3]).sortableSize, 3)
        XCTAssertEqual(overlay.sizeDisplay(for: paths.last!).sortableSize, Int64(limit + 2))

        overlay.removeSizes(paths: paths)
    }

    func testNewSessionCanUpdateStickySizeOnRecalculate() {
        let overlay = DirectoryMetadataOverlay.shared
        overlay.beginSession(generation: 60)
        overlay.apply(path: "/tmp/recalc", result: .complete(10), generation: 60)

        overlay.beginSession(generation: 61)
        overlay.apply(path: "/tmp/recalc", result: .complete(99), generation: 61)

        XCTAssertEqual(overlay.sizeDisplay(for: "/tmp/recalc").sortableSize, 99)
    }
}
