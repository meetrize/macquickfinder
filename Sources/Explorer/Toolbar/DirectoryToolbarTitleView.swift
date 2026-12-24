import AppKit
import FileList
import SwiftUI

/// 工具栏当前目录标题：单击在「目录名 / 完整路径」间切换；双击复制完整路径。
struct DirectoryToolbarTitleView: View {
    let directoryPath: String
    @Binding var showsFullPath: Bool
    var onCopiedPath: ((String) -> Void)? = nil

    @State private var labelWidth: CGFloat = 180
    @State private var pendingToggleWork: DispatchWorkItem?

    private var fullPath: String {
        let trimmed = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return (trimmed as NSString).standardizingPath
    }

    private var basename: String {
        guard !fullPath.isEmpty else { return "MeoFind" }
        return PathDisplayAbbreviation.basename(for: fullPath)
    }

    private var titleFont: NSFont {
        .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    }

    private var displayText: String {
        guard !fullPath.isEmpty else { return "MeoFind" }
        if showsFullPath {
            return PathDisplayAbbreviation.fit(fullPath, maxWidth: max(labelWidth, 40), font: titleFont)
        }
        return basename
    }

    private var tooltipText: String {
        fullPath.isEmpty ? "MeoFind" : fullPath
    }

    var body: some View {
        Text(displayText)
            .font(.system(size: NSFont.systemFontSize, weight: .semibold))
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(minWidth: 48, idealWidth: 160, maxWidth: 360, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: DirectoryTitleWidthKey.self, value: geo.size.width)
                }
            )
            .onPreferenceChange(DirectoryTitleWidthKey.self) { width in
                guard width > 0, abs(width - labelWidth) > 0.5 else { return }
                labelWidth = width
            }
            .instantHoverTooltip(tooltipText)
            .accessibilityLabel(tooltipText)
            .accessibilityHint(L10n.Toolbar.DirectoryTitle.accessibilityHint)
            .onTapGesture(count: 2) {
                pendingToggleWork?.cancel()
                pendingToggleWork = nil
                copyFullPath()
            }
            .onTapGesture(count: 1) {
                scheduleToggleFullPath()
            }
    }

    private func scheduleToggleFullPath() {
        guard !fullPath.isEmpty else { return }
        pendingToggleWork?.cancel()
        let work = DispatchWorkItem {
            showsFullPath.toggle()
        }
        pendingToggleWork = work
        // 略延迟，避免双击时先触发单击切换。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func copyFullPath() {
        guard !fullPath.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(fullPath, forType: .string)
        onCopiedPath?(fullPath)
    }
}

private struct DirectoryTitleWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
