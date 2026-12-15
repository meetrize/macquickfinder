import AppKit
import SwiftUI

struct DirectoryContentSearchToolbarSearch: View {
    @Binding var searchMode: DirectorySearchMode
    @Binding var searchText: String
    @Binding var contentQuery: String
    @Binding var activeBarField: BarTextFieldID?
    @Binding var isFilterExpanded: Bool

    /// 由 ContentView 传入的宿主窗口（工具栏也会跟踪；此处作兜底同步）。
    var hostWindow: NSWindow? = nil

    @Environment(\.toolbarResponsiveSearchFieldWidth) private var searchFieldWidth

    private static let spacing: CGFloat = 4
    private static let estimatedAccessoryWidth: CGFloat = 52

    @State private var accessoryWidth: CGFloat = Self.estimatedAccessoryWidth

    private var activeQueryBinding: Binding<String> {
        Binding(
            get: { searchMode == .content ? contentQuery : searchText },
            set: { newValue in
                if searchMode == .content {
                    contentQuery = newValue
                } else {
                    searchText = newValue
                }
            }
        )
    }

    private var prompt: String {
        searchMode == .content ? L10n.Search.contentPrompt : L10n.Search.prompt
    }

    private var showsSearchField: Bool {
        searchFieldWidth > 0
    }

    private var totalWidth: CGFloat {
        if showsSearchField {
            return searchFieldWidth + accessoryWidth + Self.spacing
        }
        return accessoryWidth
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            if showsSearchField {
                BarTextField(
                    fieldID: .search,
                    prompt: prompt,
                    text: activeQueryBinding,
                    activeField: $activeBarField,
                    icon: "magnifyingglass",
                    shape: .capsule,
                    showsClearButton: true,
                    clearTextOnEscape: true,
                    height: DirectoryContentSearchToolbarMetrics.controlHeight + 2
                )
                .frame(width: searchFieldWidth)
                .layoutPriority(0)
            }

            accessories
                .fixedSize()
                .layoutPriority(1)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ToolbarSearchAccessoryWidthKey.self,
                            value: proxy.size.width
                        )
                    }
                )
        }
        .frame(width: totalWidth, alignment: .trailing)
        .layoutPriority(-1)
        .onPreferenceChange(ToolbarSearchAccessoryWidthKey.self) { width in
            guard width > 0, abs(width - accessoryWidth) > 0.5 else { return }
            accessoryWidth = width
        }
        .animation(.easeInOut(duration: 0.12), value: searchFieldWidth)
    }

    @ViewBuilder
    private var accessories: some View {
        HStack(spacing: Self.spacing) {
            DirectoryContentSearchModePicker(selection: $searchMode)

            if searchMode == .content {
                Button {
                    isFilterExpanded.toggle()
                } label: {
                    Image(systemName: isFilterExpanded ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.Search.filterTitle)
            }
        }
    }
}
