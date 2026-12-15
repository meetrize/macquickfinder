import AppKit
import SwiftUI

/// 把工具栏观察范围收窄到本 modifier：`ToolbarCustomizationStore` 变更不再重绘整个文件浏览器。
struct ExplorerToolbarCustomizationChrome<SearchContent: View>: ViewModifier {
    @ObservedObject var store: ToolbarCustomizationStore
    let environment: ExplorerToolbarEnvironment
    var hostWindow: NSWindow? = nil
    @ViewBuilder var searchContent: () -> SearchContent

    @State private var windowWidth: CGFloat = 0
    @State private var searchAccessoryWidth: CGFloat = 52

    func body(content: Content) -> some View {
        content
            .background {
                ToolbarHostWindowWidthReader(window: hostWindow, width: $windowWidth)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .onAppear {
                if let width = hostWindow?.frame.width, width > 0 {
                    windowWidth = width
                }
            }
            .onChange(of: hostWindow) { window in
                if let width = window?.frame.width, width > 0 {
                    windowWidth = width
                }
            }
            .toolbar {
                ExplorerDynamicToolbar(
                    store: store,
                    environment: environment,
                    windowWidth: effectiveWindowWidth,
                    searchAccessoryWidth: $searchAccessoryWidth,
                    searchContent: searchContent
                )
            }
    }

    private var effectiveWindowWidth: CGFloat {
        if windowWidth > 0 { return windowWidth }
        if let hostWindow, hostWindow.frame.width > 0 { return hostWindow.frame.width }
        return 1200
    }
}
