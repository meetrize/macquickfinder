import XCTest
@testable import Explorer

final class AIMarkdownParserTests: XCTestCase {
    func testParsesGFMTableAsTableBlock() {
        let markdown = """
        | Name | Size |
        | --- | --- |
        | a.txt | 12 |
        | b.md | 34 |
        """
        let blocks = AIMarkdownParser.parse(markdown)
        guard case .table(let table)? = blocks.first(where: {
            if case .table = $0 { return true }
            return false
        }) else {
            return XCTFail("expected a table block, got \(blocks)")
        }
        XCTAssertEqual(table.columnCount, 2)
        XCTAssertFalse(table.headers.isEmpty)
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertTrue(String(table.headers[0].characters).contains("Name"))
        XCTAssertTrue(String(table.rows[0][0].characters).contains("a.txt"))
    }

    func testParsesHeadingsListsAndCode() {
        let markdown = """
        ## Title

        - one
        - two

        ```swift
        print(1)
        ```
        """
        let blocks = AIMarkdownParser.parse(markdown)
        XCTAssertTrue(blocks.contains { if case .heading(2, _) = $0 { return true }; return false })
        XCTAssertTrue(blocks.contains { if case .listItem = $0 { return true }; return false })
        XCTAssertTrue(blocks.contains { if case .codeBlock(_, let code) = $0 { return code.contains("print") }; return false })
    }

    func testEmptyMarkdownReturnsEmpty() {
        XCTAssertTrue(AIMarkdownParser.parse("   ").isEmpty)
    }
}
