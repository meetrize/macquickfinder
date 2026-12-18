import AppKit
import SwiftUI

enum SettingsWindowMetrics {
    static let defaultWidth: CGFloat = 560
    static let defaultHeight: CGFloat = 560
    static let minWidth: CGFloat = 520
    static let minHeight: CGFloat = 420
}

@MainActor
final class SettingsWindowPresenter: NSObject {
    static let shared = SettingsWindowPresenter()

    private var window: NSWindow?
    private(set) var pendingPrefillExtension: String?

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

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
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
    NotificationCenter.default.post(name: .openGeneralSettingsRequested, object: nil)
    SettingsWindowPresenter.shared.openSettingsWindow()
}

@MainActor
func openAISettings() {
    NotificationCenter.default.post(name: .openAISettingsRequested, object: nil)
    SettingsWindowPresenter.shared.openSettingsWindow()
}
