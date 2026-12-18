import AppKit
import SwiftUI

@MainActor
enum FilePropertiesWindowController {
    private static var sessions: [ObjectIdentifier: FilePropertiesWindowSession] = [:]

    static func show(items: [FileItem]) {
        guard !items.isEmpty else { return }

        let viewModel = FilePropertiesWindowViewModel(items: items)
        let rootView = FilePropertiesWindowView(viewModel: viewModel)
            .applyInterfaceLanguageEnvironment(forceRebuildIdentity: false)

        let hostingView = NSHostingView(rootView: rootView)

        let initialSize = NSSize(width: 740, height: 580)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        window.title = L10n.Properties.windowTitle
        window.minSize = NSSize(width: 680, height: 480)
        window.center()
        window.isReleasedWhenClosed = false

        window.contentView = hostingView
        hostingView.frame = window.contentView?.bounds ?? .zero
        hostingView.autoresizingMask = [.width, .height]

        if let parentWindow = NSApp.keyWindow {
            let originX = parentWindow.frame.midX - window.frame.width / 2
            let originY = parentWindow.frame.midY - window.frame.height / 2
            window.setFrameOrigin(NSPoint(x: originX, y: originY))
        }

        let session = FilePropertiesWindowSession(viewModel: viewModel, window: window)
        window.delegate = session
        sessions[ObjectIdentifier(window)] = session

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    fileprivate static func releaseSession(for window: NSWindow) {
        sessions.removeValue(forKey: ObjectIdentifier(window))
    }
}

@MainActor
private final class FilePropertiesWindowSession: NSObject, NSWindowDelegate {
    let viewModel: FilePropertiesWindowViewModel
    weak var window: NSWindow?

    init(viewModel: FilePropertiesWindowViewModel, window: NSWindow) {
        self.viewModel = viewModel
        self.window = window
        super.init()
    }

    func windowWillClose(_ notification: Notification) {
        viewModel.flushPendingSaves()
        if let window {
            FilePropertiesWindowController.releaseSession(for: window)
        }
    }
}
