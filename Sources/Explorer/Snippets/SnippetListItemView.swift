import AppKit
import FileList
import SwiftUI

struct SnippetListItemView: View {
    let snippet: Snippet
    let isSelected: Bool
    let onExecute: () -> Void
    let onSelect: () -> Void

    /// 只用一个单击手势自行判定双击，避免与外层 `onTapGesture(count: 2)` 互相抢事件。
    @State private var lastClickUptime: TimeInterval = 0

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(snippet.name)
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                if let badge = snippet.scope.shortBadge {
                    Text(badge)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(snippetContentPreview(snippet.content))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { handleContentTap() }

            Button(action: onExecute) {
                Image(systemName: "play.fill")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .instantHoverTooltip("执行")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
        .cornerRadius(6)
        .background {
            HoverTooltipAnchor(text: snippet.content)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                onSelect()
            }
        }
    }

    private func handleContentTap() {
        let now = ProcessInfo.processInfo.systemUptime
        let isDoubleClick = lastClickUptime > 0
            && now - lastClickUptime <= NSEvent.doubleClickInterval

        if isDoubleClick {
            lastClickUptime = 0
            onExecute()
        } else {
            lastClickUptime = now
            onSelect()
        }
    }
}
