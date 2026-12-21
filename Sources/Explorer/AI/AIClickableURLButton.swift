import AppKit
import SwiftUI

/// 应用建议 / 本机执行结果里的可点 URL：优先在预览面板打开。
struct AIClickableURLButton: View {
    let urlString: String
    var tint: Color = .accentColor
    var timeout: TimeInterval = 30

    var body: some View {
        Button {
            open()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "link")
                    .font(.system(size: 10))
                Text(urlString)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
        .help(L10n.AI.Actions.localOpenURLHelp)
    }

    private func open() {
        if let url = AIURLPreviewController.parseUserEnteredURL(urlString),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            Task { @MainActor in
                _ = await AIURLPreviewController.shared.presentAndLoad(url, timeout: timeout)
            }
            return
        }
        if let url = URL(string: urlString), NSWorkspace.shared.open(url) {
            return
        }
        let path = (urlString as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }
}
