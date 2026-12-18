import AppKit
import SwiftUI

enum SettingsWindowMetrics {
    static let defaultWidth: CGFloat = 860
    static let defaultHeight: CGFloat = 720
    static let minWidth: CGFloat = 760
    static let minHeight: CGFloat = 560
}

@MainActor
final class SettingsWindowPresenter: NSObject {
    static let shared = SettingsWindowPresenter()

    private var window: NSWindow?
    private(set) var pendingPrefillExtension: String?
    /// 冷启动设置窗时，通知可能早于 `SettingsView` 订阅发出；用 pending tab 在 `onAppear` 落位。
    private(set) var pendingSelectedTab: SettingsTab?

    private override init() {
        super.init()
    }

    func stagePrefillExtension(_ ext: String?) {
        pendingPrefillExtension = ext
    }

    func consumePendingPrefillExtension() -> String? {
        defer { pendingPrefillExtension = nil }
        return pendingPrefillExtension
    }

    func stageSelectedTab(_ tab: SettingsTab?) {
        pendingSelectedTab = tab
    }

    func consumePendingSelectedTab() -> SettingsTab? {
        defer { pendingSelectedTab = nil }
        return pendingSelectedTab
    }

    func show() {
        if let window {
            let frame = window.frame
            let needsGrow =
                frame.width < SettingsWindowMetrics.minWidth
                || frame.height < SettingsWindowMetrics.minHeight
            if needsGrow {
                var next = frame
                next.size.width = max(frame.width, SettingsWindowMetrics.defaultWidth)
                next.size.height = max(frame.height, SettingsWindowMetrics.defaultHeight)
                window.setFrame(next, display: true)
            }
            window.minSize = NSSize(
                width: SettingsWindowMetrics.minWidth,
                height: SettingsWindowMetrics.minHeight
            )
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            // 窗已在：切 tab 靠 Notification；丢掉冷启动 pending，避免下次误用
            _ = consumePendingSelectedTab()
            _ = consumePendingPrefillExtension()
            return
        }

        let newWindow = makeWindow()
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openSettingsWindow() {
        show()
    }

    /// 语言切换后只更新标题；勿重建 `NSHostingView`，否则 Picker 二次打开会全屏并崩溃。
    func updateTitleAfterLanguageChange() {
        window?.title = L10n.Settings.windowTitle
    }
}

@MainActor
private extension SettingsWindowPresenter {
    func makeWindow() -> NSWindow {
        let initialSize = NSSize(
            width: SettingsWindowMetrics.defaultWidth,
            height: SettingsWindowMetrics.defaultHeight
        )
        let newWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        newWindow.delegate = self
        newWindow.title = L10n.Settings.windowTitle
        newWindow.minSize = NSSize(
            width: SettingsWindowMetrics.minWidth,
            height: SettingsWindowMetrics.minHeight
        )
        newWindow.center()
        newWindow.isReleasedWhenClosed = false
        installContent(in: newWindow)
        return newWindow
    }

    func installContent(in window: NSWindow) {
        let rootView = SettingsView()
            // 设置窗保留视图身份，只靠 locale/revision 环境刷新文案。
            .applyInterfaceLanguageEnvironment(forceRebuildIdentity: false)
            .frame(
                minWidth: SettingsWindowMetrics.minWidth,
                minHeight: SettingsWindowMetrics.minHeight
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        let hostingView = NSHostingView(rootView: rootView)
        window.contentView = hostingView
        hostingView.frame = window.contentView?.bounds ?? .zero
        hostingView.autoresizingMask = [.width, .height]
    }
}

extension SettingsWindowPresenter: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

@MainActor
func openPreviewSettings(prefillExtension: String? = nil) {
    SettingsWindowPresenter.shared.stageSelectedTab(.preview)
    SettingsWindowPresenter.shared.stagePrefillExtension(prefillExtension)

    if let prefillExtension, !prefillExtension.isEmpty {
        NotificationCenter.default.post(
            name: .openPreviewSettingsRequested,
            object: nil,
            userInfo: ["extension": prefillExtension]
        )
    } else {
        NotificationCenter.default.post(name: .openPreviewSettingsRequested, object: nil)
    }

    SettingsWindowPresenter.shared.openSettingsWindow()
}

extension Notification.Name {
    static let openGeneralSettingsRequested = Notification.Name("openGeneralSettingsRequested")
    static let openAISettingsRequested = Notification.Name("openAISettingsRequested")
}

@MainActor
func openGeneralSettings() {
    SettingsWindowPresenter.shared.stageSelectedTab(.general)
    NotificationCenter.default.post(name: .openGeneralSettingsRequested, object: nil)
    SettingsWindowPresenter.shared.openSettingsWindow()
}

@MainActor
func openAISettings() {
    SettingsWindowPresenter.shared.stageSelectedTab(.ai)
    NotificationCenter.default.post(name: .openAISettingsRequested, object: nil)
    SettingsWindowPresenter.shared.openSettingsWindow()
}
