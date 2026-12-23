import XCTest
import FileList
@testable import Explorer

final class ContextMenuActionMatcherTests: XCTestCase {
    func testFileOnlyHiddenOnBlank() {
        let item = ContextMenuActionItem(
            title: "Edit",
            targets: [.file],
            actionKind: .runShell,
            shellCommand: "echo %p"
        )
        let blank = ContextMenuBuildContext(surface: .blank, selectedItems: [], cwd: "/tmp")
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(for: item, context: blank),
            .hidden
        )
    }

    func testBlankOnlyHiddenOnFileRow() {
        let item = ContextMenuActionItem(
            title: "New here",
            targets: [.blank],
            actionKind: .runShell,
            shellCommand: "pwd"
        )
        let file = makeFileItem(name: "a.txt", isDirectory: false)
        let ctx = ContextMenuBuildContext(surface: .file, selectedItems: [file], cwd: "/tmp")
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(for: item, context: ctx),
            .hidden
        )
    }

    func testExtensionFilter() {
        let item = ContextMenuActionItem(
            title: "PNG",
            targets: [.file],
            extensions: ["png"],
            actionKind: .runShell,
            shellCommand: "echo"
        )
        let png = makeFileItem(name: "a.png", isDirectory: false)
        let txt = makeFileItem(name: "a.txt", isDirectory: false)
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(
                for: item,
                surfaces: [.file],
                selectedItems: [png]
            ),
            .visible
        )
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(
                for: item,
                surfaces: [.file],
                selectedItems: [txt]
            ),
            .hidden
        )
    }

    func testDisabledItemHidden() {
        var item = ContextMenuActionItem(
            title: "Off",
            targets: [.file, .folder, .blank],
            actionKind: .separator
        )
        item.enabled = false
        let ctx = ContextMenuBuildContext(surface: .blank, selectedItems: [], cwd: "/tmp")
        XCTAssertEqual(ContextMenuActionMatcher.visibility(for: item, context: ctx), .hidden)
    }

    func testMixedSelectionShowsFileAndFolderTargets() {
        let fileOnly = ContextMenuActionItem(
            title: "File",
            targets: [.file],
            actionKind: .revealInFinder
        )
        let folderOnly = ContextMenuActionItem(
            title: "Folder",
            targets: [.folder],
            actionKind: .revealInFinder
        )
        let both = ContextMenuActionItem(
            title: "Both",
            targets: [.file, .folder],
            actionKind: .revealInFinder
        )
        let file = makeFileItem(name: "a.txt", isDirectory: false)
        let folder = makeFileItem(name: "Dir", isDirectory: true)
        let surfaces: Set<ContextMenuSurface> = [.file, .folder]
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(for: fileOnly, surfaces: surfaces, selectedItems: [file, folder]),
            .visible
        )
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(for: folderOnly, surfaces: surfaces, selectedItems: [file, folder]),
            .visible
        )
        XCTAssertEqual(
            ContextMenuActionMatcher.visibility(for: both, surfaces: surfaces, selectedItems: [file, folder]),
            .visible
        )
    }

    func testJSONRoundTrip() throws {
        let item = ContextMenuActionItem(
            title: "VS Code",
            placement: .beforeSnippets,
            targets: [.file, .folder],
            actionKind: .openWithApp,
            applicationPath: "/Applications/Visual Studio Code.app",
            openAppMode: .openSelection
        )
        let file = ContextMenuActionsFile(items: [item])
        let data = try JSONEncoder().encode(file)
        let decoded = try JSONDecoder().decode(ContextMenuActionsFile.self, from: data)
        XCTAssertEqual(decoded.items.first?.title, "VS Code")
        XCTAssertEqual(decoded.items.first?.placement, .beforeSnippets)
        XCTAssertEqual(decoded.items.first?.actionKind, .openWithApp)
    }

    private func makeFileItem(name: String, isDirectory: Bool) -> FileItem {
        let url = URL(fileURLWithPath: "/tmp/\(name)", isDirectory: isDirectory)
        return FileItem(
            id: url.path,
            url: url,
            name: name,
            isDirectory: isDirectory,
            modificationDate: .distantPast,
            creationDate: .distantPast,
            size: 0,
            isHidden: false,
            fileType: url.pathExtension,
            sizeDisplay: "0 B",
            dateDisplay: "",
            creationDateDisplay: "",
            finderComment: "",
            tags: []
        )
    }
}
