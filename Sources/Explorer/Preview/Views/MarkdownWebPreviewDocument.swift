import CoreGraphics
import Foundation

/// 组装 Markdown WKWebView 的本地 HTML（内联 CSS / marked / runtime；可选内联 mermaid）。
enum MarkdownWebPreviewDocument {
    struct Options: Equatable {
        var themeIsDark: Bool
        var zoomScale: CGFloat
        var textContentInset: CGFloat
        var includeMermaid: Bool
        var truncated: Bool
        var truncatedHint: String
    }

    static func containsMermaidFence(_ markdown: String) -> Bool {
        markdown.range(
            of: #"```\s*mermaid\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    static func isTruncatedContent(_ markdown: String) -> Bool {
        markdown.contains(TextFilePreviewReader.truncationMarker)
    }

    static func makeHTML(
        markdown: String,
        options: Options,
        css: String,
        markedJS: String,
        runtimeJS: String,
        mermaidJS: String?
    ) -> String {
        let theme = options.themeIsDark ? "dark" : "light"
        let zoom = String(format: "%.4f", Double(max(0.5, min(3, options.zoomScale))))
        let inset = Int(max(0, options.textContentInset).rounded())
        let markdownJSON = jsonString(markdown)
        let hintJSON = jsonString(options.truncatedHint)
        let mermaidBlock: String = {
            guard options.includeMermaid, let mermaidJS, !mermaidJS.isEmpty else { return "" }
            return "<script>\n\(mermaidJS)\n</script>\n"
        }()

        return """
        <!DOCTYPE html>
        <html data-theme="\(theme)">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <style>
        \(css)
          </style>
          <script>
        \(markedJS)
          </script>
        \(mermaidBlock)  <script>
        \(runtimeJS)
          </script>
        </head>
        <body>
          <article id="content" class="markdown-body"></article>
          <script>
            (function() {
              var markdown = \(markdownJSON);
              window.meofindMarkdown.setInset(\(inset));
              window.meofindMarkdown.render(markdown, {
                theme: "\(theme)",
                zoom: \(zoom),
                truncated: \(options.truncated ? "true" : "false"),
                truncatedHint: \(hintJSON)
              });
            })();
          </script>
        </body>
        </html>
        """
    }

    private static func jsonString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }
}
