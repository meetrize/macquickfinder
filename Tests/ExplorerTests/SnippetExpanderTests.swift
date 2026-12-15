import XCTest
@testable import Explorer

final class SnippetExpanderTests: XCTestCase {
    private func file(path: String) -> FileItem {
        FileItem(
            id: path,
            url: URL(fileURLWithPath: path),
            name: (path as NSString).lastPathComponent,
            isDirectory: false,
            modificationDate: Date(),
            creationDate: Date(),
            size: 100,
            isHidden: false,
            fileType: (path as NSString).pathExtension,
            sizeDisplay: "100",
            dateDisplay: "",
            creationDateDisplay: "",
            finderComment: "",
            tags: []
        )
    }

    func testExpandDirectory() throws {
        let ctx = SnippetExecutionContext(cwd: "/Users/me/Projects", selectedItems: [])
        let result = try SnippetExpander.expand("ls %d", context: ctx)
        XCTAssertTrue(result.contains("Projects"))
    }

    func testExpandSinglePath() throws {
        let f = file(path: "/Users/me/file.txt")
        let ctx = SnippetExecutionContext(cwd: "/Users/me", selectedItems: [f])
        let result = try SnippetExpander.expand("stat %p", context: ctx)
        XCTAssertTrue(result.contains("file.txt"))
    }

    func testRequiresSelectionForPercentP() {
        let ctx = SnippetExecutionContext(cwd: "/Users/me", selectedItems: [])
        XCTAssertThrowsError(try SnippetExpander.expand("stat %p", context: ctx)) { error in
            XCTAssertEqual(error as? SnippetExpansionError, .requiresSingleSelection)
        }
    }

    func testRequiresFileForPercentF() {
        let dir = FileItem(
            id: "/d",
            url: URL(fileURLWithPath: "/d"),
            name: "d",
            isDirectory: true,
            modificationDate: Date(),
            creationDate: Date(),
            size: 0,
            isHidden: false,
            fileType: "文件夹",
            sizeDisplay: "",
            dateDisplay: "",
            creationDateDisplay: "",
            finderComment: "",
            tags: []
        )
        let ctx = SnippetExecutionContext(cwd: "/", selectedItems: [dir])
        XCTAssertThrowsError(try SnippetExpander.expand("%f", context: ctx)) { error in
            XCTAssertEqual(error as? SnippetExpansionError, .requiresFileSelection)
        }
    }

    func testShellQuotesMetacharacterFileName() throws {
        let evil = file(path: "/tmp/$(touch /tmp/pwned).txt")
        let ctx = SnippetExecutionContext(cwd: "/tmp", selectedItems: [evil])
        let nameExpanded = try SnippetExpander.expand("echo %n", context: ctx, scriptType: .shell)
        XCTAssertEqual(nameExpanded, "echo '$(touch /tmp/pwned).txt'")
        XCTAssertFalse(nameExpanded.contains("echo $(touch"))

        let pathExpanded = try SnippetExpander.expand("stat %p", context: ctx, scriptType: .shell)
        XCTAssertTrue(pathExpanded.hasPrefix("stat '"))
        XCTAssertTrue(pathExpanded.hasSuffix("'"))
        XCTAssertTrue(pathExpanded.contains("$(touch /tmp/pwned).txt"))
    }

    func testShellQuotesDirectoryAndHome() throws {
        let ctx = SnippetExecutionContext(cwd: "/tmp/demo dir", selectedItems: [])
        let cwdExpanded = try SnippetExpander.expand("ls %d", context: ctx, scriptType: .shell)
        XCTAssertEqual(cwdExpanded, "ls '/tmp/demo dir'")
    }

    func testAppleScriptEscapesQuoteInPath() throws {
        let f = file(path: #"/tmp/say "hi".txt"#)
        let ctx = SnippetExecutionContext(cwd: "/tmp", selectedItems: [f])
        let result = try SnippetExpander.expand(
            #"POSIX file "%p" as alias"#,
            context: ctx,
            scriptType: .appleScript
        )
        XCTAssertEqual(result, #"POSIX file "/tmp/say \"hi\".txt" as alias"#)
    }
}
