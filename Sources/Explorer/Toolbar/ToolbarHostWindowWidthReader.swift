import AppKit
import SwiftUI

/// 跟踪宿主窗口宽度；优先使用传入的 `window`，否则从视图层级解析。
struct ToolbarHostWindowWidthReader: NSViewRepresentable {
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
                    guard let self, let fallbackView, let window = fallbackView.window else { return }
                    self.bind(explicitWindow: window, fallbackView: fallbackView)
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
