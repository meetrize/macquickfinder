import AppKit
import SwiftUI

struct DirectoryContentSearchToolbarSearch: View {
    @Binding var searchMode: DirectorySearchMode
    @Binding var searchText: String
    @Binding var contentQuery: String
    @Binding var activeBarField: BarTextFieldID?
    @Binding var isFilterExpanded: Bool

    /// 由 ContentView 传入的宿主窗口，保证能可靠收到缩放通知。
    var hostWindow: NSWindow? = nil

    @ObservedObject private var toolbarStore = ToolbarCustomizationStore.shared
    @State private var windowWidth: CGFloat = 0

    private static let spacing: CGFloat = 4
    private static let maxSearchWidth: CGFloat = 240
    /// 再短就几乎挤成一团：隐藏搜索框，只保留模式切换等配件。
    private static let hideSearchBelow: CGFloat = 56
    private static let estimatedAccessoryWidth: CGFloat = 52
    private static let trafficAndPadding: CGFloat = 96
    private static let titleReserve: CGFloat = 132
    private static let trailingMargin: CGFloat = 20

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

    /// 估算左侧交通灯 + 标题 + 工具栏图标占用，剩余给搜索簇。
    private var reservedNonSearchWidth: CGFloat {
        let layout = toolbarStore.workingLayout
        let iconCount =
            layout.items(in: .leading).count
            + layout.items(in: .main).count
            + layout.items(in: .trailing).count
        let iconStride = ExplorerToolbarMetrics.iconHitSize + ExplorerToolbarMetrics.iconSpacing
        // 分组分隔线约几个
        let dividerExtra = CGFloat(max(0, ToolbarMainGroup.allCases.count - 1)) * 6
        return Self.trafficAndPadding
            + Self.titleReserve
            + CGFloat(iconCount) * iconStride
            + dividerExtra
            + Self.trailingMargin
    }

    private var effectiveWindowWidth: CGFloat {
        if windowWidth > 0 { return windowWidth }
        if let hostWindow, hostWindow.frame.width > 0 { return hostWindow.frame.width }
        return 1200
    }

    /// 随窗口与工具栏占用主动压缩；窄到极限后为 0（隐藏）。
    private var searchFieldWidth: CGFloat {
        let availableForCluster = effectiveWindowWidth - reservedNonSearchWidth
        let availableForField = availableForCluster - accessoryWidth - Self.spacing
        guard availableForField >= Self.hideSearchBelow else { return 0 }
        return min(Self.maxSearchWidth, availableForField)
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
        .background {
            ToolbarSearchWindowWidthReader(window: hostWindow, width: $windowWidth)
        }
        .onAppear {
            syncWindowWidth()
        }
        .onChange(of: hostWindow) { _ in
            syncWindowWidth()
        }
        .onPreferenceChange(ToolbarSearchAccessoryWidthKey.self) { width in
            guard width > 0, abs(width - accessoryWidth) > 0.5 else { return }
            accessoryWidth = width
        }
        .animation(.easeInOut(duration: 0.12), value: searchFieldWidth)
    }

    private func syncWindowWidth() {
        if let width = hostWindow?.frame.width, width > 0 {
            windowWidth = width
        }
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

private struct ToolbarSearchAccessoryWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 跟踪宿主窗口宽度；优先使用传入的 `window`，否则从视图层级解析。
private struct ToolbarSearchWindowWidthReader: NSViewRepresentable {
    var window: NSWindow?
    @Binding var width: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(width: $width)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.isHidden = true
        context.coordinator.bind(explicitWindow: window, fallbackView: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.bind(explicitWindow: window, fallbackView: nsView)
    }

    final class Coordinator {
        private var binding: Binding<CGFloat>
        private weak var observedWindow: NSWindow?
        private var resizeObserver: NSObjectProtocol?

        init(width: Binding<CGFloat>) {
            binding = width
        }

        deinit {
            clearObserver()
        }

        func bind(explicitWindow: NSWindow?, fallbackView: NSView) {
            let target = explicitWindow ?? fallbackView.window
            if observedWindow !== target {
                clearObserver()
                observedWindow = target
                if let target {
                    resizeObserver = NotificationCenter.default.addObserver(
                        forName: NSWindow.didResizeNotification,
                        object: target,
                        queue: .main
                    ) { [weak self] _ in
                        self?.publish(target.frame.width)
                    }
                }
            }

            if let target {
                publish(target.frame.width)
            } else if explicitWindow == nil {
                DispatchQueue.main.async { [weak self, weak fallbackView] in
                    guard let self, let window = fallbackView?.window else { return }
                    self.bind(explicitWindow: window, fallbackView: fallbackView!)
                }
            }
        }

        private func publish(_ width: CGFloat) {
            guard width > 0, abs(binding.wrappedValue - width) > 0.5 else { return }
            binding.wrappedValue = width
        }

        private func clearObserver() {
            if let resizeObserver {
                NotificationCenter.default.removeObserver(resizeObserver)
                self.resizeObserver = nil
            }
            observedWindow = nil
        }
    }
}
