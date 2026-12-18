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
            // 外部清空（发送后）时强制重测，避免沿用旧 usedRect 高度。
            lastReportedHeight = -1
            recalculateHeight()
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            suppressSync = true
            text = textView.string
            suppressSync = false
            recalculateHeight()
        }

        /// 有内容按文字高度适配；无内容回落单行。发送清空后也必须走这条路径。
        func recalculateHeight() {
            guard let textView, let scrollView, let container = textView.textContainer else { return }

            let raw = textView.string
            let hasContent = !raw.isEmpty
            guard hasContent else {
                applyHeight(minHeight, contentExceedsMax: false, scrollView: scrollView)
                scrollView.documentView?.scroll(.zero)
                return
            }

            let width = max(scrollView.contentSize.width, scrollView.bounds.width, 1)
            container.containerSize = NSSize(
                width: width,
                height: CGFloat.greatestFiniteMagnitude
            )
            if let layoutManager = textView.layoutManager {
                let fullRange = NSRange(location: 0, length: (raw as NSString).length)
                layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
                layoutManager.ensureLayout(for: container)
            }

            let measured = measuredTextHeight(in: textView, width: width)
            let used = textView.layoutManager?.usedRect(for: container).height ?? 0
            // 以字符串测量为准（增删/清空都能收回高度）；usedRect 仅在测量失败时回退。
            let textHeight = measured > 0.5 ? measured : used
            let inset = textView.textContainerInset.height * 2
            let contentHeight = ceil(textHeight + inset)
            let clamped = min(max(contentHeight, minHeight), maxHeight)
            applyHeight(clamped, contentExceedsMax: contentHeight > maxHeight + 0.5, scrollView: scrollView)
        }

        private func measuredTextHeight(in textView: NSTextView, width: CGFloat) -> CGFloat {
            let font = textView.font ?? NSFont.systemFont(ofSize: 12)
            let rect = (textView.string as NSString).boundingRect(
                with: NSSize(width: max(width, 1), height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            )
            return ceil(rect.height)
        }

        private func applyHeight(
            _ height: CGFloat,
            contentExceedsMax: Bool,
            scrollView: NSScrollView
        ) {
            scrollView.hasVerticalScroller = contentExceedsMax
            guard abs(height - lastReportedHeight) > 0.5 else { return }
            lastReportedHeight = height
            // updateNSView 同步写 @State 会被 SwiftUI 丢弃；统一异步回传高度。
            let report = onHeightChange
            DispatchQueue.main.async {
                report(height)
            }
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

/// 发送按钮配色（对齐参考图取样：灰 #909090 / 绿 #00B868 / 停止环 #707070）。
enum AIComposerSendStyle {
    static let sendDisabled = Color(red: 144 / 255, green: 144 / 255, blue: 144 / 255)
    static let sendEnabled = Color(red: 0 / 255, green: 184 / 255, blue: 104 / 255)
    static let stopFill = Color(red: 240 / 255, green: 240 / 255, blue: 240 / 255)
    static let stopInk = Color(red: 112 / 255, green: 112 / 255, blue: 112 / 255)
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
