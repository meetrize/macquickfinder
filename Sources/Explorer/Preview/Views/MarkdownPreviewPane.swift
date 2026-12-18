import SwiftUI

/// Markdown 预览面板：可选目录提纲侧栏 + WKWebView 正文。
struct MarkdownPreviewPane: View {
    @ObservedObject var session: PreviewSession
    let markdown: String
    let baseDirectoryURL: URL
    var textContentInset: CGFloat = 0
    @Binding var previewTextSelectionActive: Bool

    @State private var outlineEntries: [MarkdownOutlineEntry] = []
    @State private var outlineJumpID = ""
    @State private var outlineJumpToken: UInt = 0

    var body: some View {
        HStack(spacing: 0) {
            if session.text.markdownOutlineVisible {
                MarkdownOutlineSidebar(entries: outlineEntries) { id in
                    outlineJumpID = id
                    outlineJumpToken &+= 1
                }
                Divider()
            }

            MarkdownWebPreview(
                markdown: markdown,
                baseDirectoryURL: baseDirectoryURL,
                textContentInset: textContentInset,
                zoomScale: $session.text.markdownPreviewScale,
                previewTextSelectionActive: $previewTextSelectionActive,
                searchQuery: $session.text.searchQuery,
                searchNextToken: $session.text.searchNextToken,
                searchPrevToken: $session.text.searchPrevToken,
                searchMatchCount: $session.text.searchMatchCount,
                searchCurrentIndex: $session.text.searchCurrentIndex,
                outlineEntries: $outlineEntries,
                outlineJumpID: outlineJumpID,
                outlineJumpToken: outlineJumpToken
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: markdown) { _ in
            outlineEntries = []
        }
        .onChange(of: session.text.markdownOutlineVisible) { visible in
            if !visible {
                outlineJumpID = ""
            }
        }
    }
}
