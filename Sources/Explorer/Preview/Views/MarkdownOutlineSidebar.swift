import SwiftUI

/// Markdown 预览左侧目录提纲。
struct MarkdownOutlineSidebar: View {
    let entries: [MarkdownOutlineEntry]
    let onSelect: (String) -> Void

    private let minLevel: Int

    init(entries: [MarkdownOutlineEntry], onSelect: @escaping (String) -> Void) {
        self.entries = entries
        self.onSelect = onSelect
        self.minLevel = entries.map(\.level).min() ?? 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Preview.Markdown.outlineTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 6)

            if entries.isEmpty {
                Text(L10n.Preview.Markdown.outlineEmpty)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(entries) { entry in
                            Button {
                                onSelect(entry.headingID)
                            } label: {
                                Text(entry.title.isEmpty ? "—" : entry.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                                    .padding(.leading, CGFloat(8 + max(0, entry.level - minLevel) * 10))
                                    .padding(.trailing, 8)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(entry.title)
                        }
                    }
                    .padding(.bottom, 10)
                }
            }
        }
        .frame(width: 188)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }
}
