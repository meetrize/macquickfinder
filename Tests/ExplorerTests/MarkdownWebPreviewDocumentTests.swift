import XCTest
@testable import Explorer

final class MarkdownWebPreviewDocumentTests: XCTestCase {
    func testBundledMarkdownPreviewResourcesExist() {
        XCTAssertNotNil(Bundle.module.url(forResource: "marked", withExtension: "min.js"))
        XCTAssertNotNil(Bundle.module.url(forResource: "markdown-preview", withExtension: "css"))
        XCTAssertNotNil(Bundle.module.url(forResource: "markdown-preview-runtime", withExtension: "js"))
        XCTAssertNotNil(Bundle.module.url(forResource: "mermaid", withExtension: "min.js"))
    }

    func testContainsMermaidFence() {
        XCTAssertTrue(MarkdownWebPreviewDocument.containsMermaidFence("```mermaid\ngraph TD; A-->B\n```"))
        XCTAssertTrue(MarkdownWebPreviewDocument.containsMermaidFence("``` Mermaid\nsequenceDiagram\n```"))
        XCTAssertFalse(MarkdownWebPreviewDocument.containsMermaidFence("```swift\nprint(1)\n```"))
    }

    func testIsTruncatedContent() {
        XCTAssertTrue(
            MarkdownWebPreviewDocument.isTruncatedContent("hello\(TextFilePreviewReader.truncationMarker)")
        )
        XCTAssertFalse(MarkdownWebPreviewDocument.isTruncatedContent("# Title\n\nbody"))
    }

    func testMakeHTMLIncludesTableFriendlyMarkedAndTheme() {
        let markdown = """
        | A | B |
        | --- | --- |
        | 1 | 2 |
        """
        let html = MarkdownWebPreviewDocument.makeHTML(
            markdown: markdown,
            options: .init(
                themeIsDark: true,
                zoomScale: 1.2,
                textContentInset: 8,
                includeMermaid: false,
                truncated: false,
                truncatedHint: "truncated"
            ),
            css: "body{}",
            markedJS: "window.marked={parse:function(x){return x;}};",
            runtimeJS: "window.meofindMarkdown={setInset:function(){},render:function(){}};",
            mermaidJS: nil
        )
        XCTAssertTrue(html.contains("data-theme=\"dark\""))
        XCTAssertTrue(html.contains("window.meofindMarkdown.render"))
        XCTAssertTrue(html.contains("| A | B |"))
        XCTAssertFalse(html.contains("mermaid.initialize"))
    }

    func testMakeHTMLOptionallyInlinesMermaid() {
        let html = MarkdownWebPreviewDocument.makeHTML(
            markdown: "```mermaid\ngraph TD; A-->B\n```",
            options: .init(
                themeIsDark: false,
                zoomScale: 1,
                textContentInset: 0,
                includeMermaid: true,
                truncated: true,
                truncatedHint: "too large"
            ),
            css: "",
            markedJS: "",
            runtimeJS: "window.meofindMarkdown={setInset:function(){},render:function(){}};",
            mermaidJS: "window.mermaid={};"
        )
        XCTAssertTrue(html.contains("window.mermaid={}"))
        XCTAssertTrue(html.contains("truncated: true"))
        XCTAssertTrue(html.contains("too large"))
    }
}
