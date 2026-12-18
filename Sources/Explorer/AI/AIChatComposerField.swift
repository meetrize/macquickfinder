import AppKit
import SwiftUI

/// AI 输入框：↩ 发送、⇧↩ 换行；高度随内容增长，超过上限后固定并显示竖向滚动条。
struct AIChatComposerField: NSViewRepresentable {
    @Binding var text: String
    var minHeight: CGFloat = AIChatComposerMetrics.minHeight
    var maxHeight: CGFloat = AIChatComposerMetrics.maxHeight
    var focusToken: UInt = 0
    var onHeightChange: (CGFloat) -> Void = { _ in }
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onHeightChange: onHeightChange, onSubmit: onSubmit)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear

        let textView = AIChatComposerTextView()
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.importsGraphics = false
        textView.font = NSFont.systemFont(ofSize: 12)
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 2, height: 4)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.delegate = context.coordinator
        textView.onSubmit = { [weak coordinator = context.coordinator] in
            coordinator?.onSubmit()
        }

        scrollView.documentView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.installKeyMonitor()
        textView.string = text
        context.coordinator.recalculateHeight()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.onHeightChange = onHeightChange
        context.coordinator.onSubmit = onSubmit
        context.coordinator.minHeight = minHeight
        context.coordinator.maxHeight = maxHeight
        if let textView = scrollView.documentView as? AIChatComposerTextView {
            textView.onSubmit = { [weak coordinator = context.coordinator] in
                coordinator?.onSubmit()
            }
        }
        context.coordinator.syncTextIfNeeded(text)
        context.coordinator.recalculateHeight()
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            context.coordinator.focusEditor()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding var text: String
        var onHeightChange: (CGFloat) -> Void
        var onSubmit: () -> Void
        var minHeight: CGFloat = AIChatComposerMetrics.minHeight
        var maxHeight: CGFloat = AIChatComposerMetrics.maxHeight
        var lastFocusToken: UInt = 0
        weak var scrollView: NSScrollView?
        weak var textView: NSTextView?
        private var suppressSync = false
        private var keyMonitor: Any?
        private var lastReportedHeight: CGFloat = -1

        init(
            text: Binding<String>,
            onHeightChange: @escaping (CGFloat) -> Void,
            onSubmit: @escaping () -> Void
        ) {
            _text = text
            self.onHeightChange = onHeightChange
            self.onSubmit = onSubmit
        }

        func focusEditor() {
            DispatchQueue.main.async { [weak self] in
                guard let textView = self?.textView as? AIChatComposerTextView,
                      let window = textView.window else { return }
                textView.allowFocusFromProgrammaticRequest()
                window.makeFirstResponder(textView)
            }
        }

        deinit {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
            }
        }

        func installKeyMonitor() {
            guard keyMonitor == nil else { return }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let textView = self.textView,
                      textView.window?.firstResponder === textView else {
                    return event
                }
                if Self.shouldSubmit(for: event) {
                    self.onSubmit()
                    return nil
                }
                // ⌘A/C/V/X/Z：先于文件列表剪贴板 Command 处理
                if TextEditingCommands.performEditAction(for: event) {
                    return nil
                }
                return event
            }
        }

        /// ↩ / ⌘↩ 发送；⇧↩ 留给换行。
        static func shouldSubmit(for event: NSEvent) -> Bool {
            guard event.keyCode == 36 || event.keyCode == 76 else { return false }
            let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
            if flags == [.shift] { return false }
            return flags.isEmpty || flags == [.command]
        }

        func syncTextIfNeeded(_ newText: String) {
            guard !suppressSync, textView?.string != newText else { return }
            textView?.string = newText
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            suppressSync = true
            text = textView.string
            suppressSync = false
            recalculateHeight()
        }

        func recalculateHeight() {
            guard let textView, let scrollView, let container = textView.textContainer else { return }
            textView.layoutManager?.ensureLayout(for: container)
            let used = textView.layoutManager?.usedRect(for: container).height ?? 0
            let inset = textView.textContainerInset.height * 2
            let contentHeight = ceil(used + inset)
            let clamped = min(max(contentHeight, minHeight), maxHeight)
            if abs(clamped - lastReportedHeight) > 0.5 {
                lastReportedHeight = clamped
                onHeightChange(clamped)
            }
            scrollView.hasVerticalScroller = contentHeight > maxHeight + 0.5
        }
    }
}

enum AIChatComposerMetrics {
    static let lineHeight: CGFloat = 17
    static let verticalInset: CGFloat = 16
    static let minVisibleLines = 1
    static let maxVisibleLines = 8

    static var minHeight: CGFloat {
        CGFloat(minVisibleLines) * lineHeight + verticalInset
    }

    static var maxHeight: CGFloat {
        CGFloat(maxVisibleLines) * lineHeight + verticalInset
    }
}

/// 支持 ⌘V/C/X/A/Z 的 AI 输入文本视图；↩ 发送、⇧↩ 换行。
private final class AIChatComposerTextView: NSTextView {
    var onSubmit: (() -> Void)?
    /// 默认 false：打开 AI 面板时不经键循环抢走文件列表焦点（否则 ⌘A 会全选输入框）。
    private var allowsFocus = false

    override var acceptsFirstResponder: Bool { allowsFocus }

    /// 仅在用户点输入框或 `focusToken` 显式请求时临时允许获焦。
    func allowFocusFromProgrammaticRequest() {
        allowsFocus = true
    }

    override func mouseDown(with event: NSEvent) {
        allowsFocus = true
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            allowsFocus = false
        }
        return resigned
    }

    override func keyDown(with event: NSEvent) {
        if AIChatComposerField.Coordinator.shouldSubmit(for: event) {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let selector = TextEditingCommands.editSelector(for: event),
           tryToPerform(selector, with: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
