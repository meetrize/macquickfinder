import AppKit
import SwiftUI

/// 聊天列表贴底状态：引用类型，便于 `DispatchQueue.async` 读到最新值。
final class AIChatScrollPinModel {
    /// 为 true 时流式输出 / 新消息才自动滚到底；用户上滚后为 false。
    var pinToBottom = true
    /// 思考面板等异步增高时合并多次贴底，避免每个 token 都排队。
    private var settleScrollWork: DispatchWorkItem?

    func resetForSessionChange() {
        pinToBottom = true
        settleScrollWork?.cancel()
        settleScrollWork = nil
    }

    func scheduleSettleScroll(_ body: @escaping () -> Void) {
        settleScrollWork?.cancel()
        let work = DispatchWorkItem(block: body)
        settleScrollWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }
}

/// 挂在 ScrollView 内容上，观察 enclosing `NSScrollView` 是否贴近底部。
struct AIChatScrollPinObserver: NSViewRepresentable {
    let pin: AIChatScrollPinModel
    var threshold: CGFloat = 64

    func makeCoordinator() -> Coordinator {
        Coordinator(pin: pin, threshold: threshold)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.pin = pin
        context.coordinator.threshold = threshold
        // 等进层级后再挂观察，否则 enclosingScrollView 可能仍为 nil。
        DispatchQueue.main.async {
            context.coordinator.attach(from: nsView)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator {
        var pin: AIChatScrollPinModel
        var threshold: CGFloat
        private weak var scrollView: NSScrollView?
        private var boundsObserver: NSObjectProtocol?
        private var lastClipMaxY: CGFloat?

        init(pin: AIChatScrollPinModel, threshold: CGFloat) {
            self.pin = pin
            self.threshold = threshold
        }

        func attach(from view: NSView) {
            guard let enclosing = view.enclosingScrollView else { return }
            if scrollView === enclosing { return }
            detach()
            scrollView = enclosing
            enclosing.contentView.postsBoundsChangedNotifications = true
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: enclosing.contentView,
                queue: .main
            ) { [weak self] _ in
                self?.handleBoundsChange()
            }
        }

        func detach() {
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
                self.boundsObserver = nil
            }
            scrollView = nil
            lastClipMaxY = nil
        }

        private func handleBoundsChange() {
            guard let scrollView else { return }
            let clip = scrollView.contentView.bounds
            let docHeight = scrollView.documentView?.bounds.height ?? 0
            let nearBottom =
                docHeight <= clip.height + 1
                || clip.maxY >= docHeight - threshold

            // 内容增高时 clip.maxY 可能不变；只有明确上滚才取消贴底。
            // 程序化贴底会增大 maxY，不会误触。
            if let last = lastClipMaxY, clip.maxY < last - 4, !nearBottom {
                pin.pinToBottom = false
            }
            if nearBottom {
                pin.pinToBottom = true
            }
            lastClipMaxY = clip.maxY
        }
    }
}
