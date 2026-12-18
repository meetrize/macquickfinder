import SwiftUI
import AppKit

struct PreviewTextSelectionActiveKey: FocusedValueKey {
    typealias Value = Bool
}

struct PreviewTextEditActiveKey: FocusedValueKey {
    typealias Value = Bool
}

struct PreviewTextEditSaveHandlerKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var previewTextSelectionActive: Bool? {
        get { self[PreviewTextSelectionActiveKey.self] }
        set { self[PreviewTextSelectionActiveKey.self] = newValue }
    }

    var previewTextEditActive: Bool? {
        get { self[PreviewTextEditActiveKey.self] }
        set { self[PreviewTextEditActiveKey.self] = newValue }
    }

    var previewTextEditSave: (() -> Void)? {
        get { self[PreviewTextEditSaveHandlerKey.self] }
        set { self[PreviewTextEditSaveHandlerKey.self] = newValue }
    }
}

enum TextEditingCommands {
    static func send(_ selector: Selector) {
        if let responder = NSApp.keyWindow?.firstResponder,
           responder.tryToPerform(selector, with: nil) {
            return
        }
        NSApp.sendAction(selector, to: nil, from: nil)
    }

    static func isFieldEditorFirstResponder(in window: NSWindow? = NSApp.keyWindow) -> Bool {
        guard let textView = window?.firstResponder as? NSTextView else { return false }
        return textView.isFieldEditor
    }

    /// `NSTextView` / 可编辑或可选 `NSTextField` 为第一响应者时，编辑快捷键应交给文本而非文件列表。
    static func isTextInputFirstResponder(in window: NSWindow? = NSApp.keyWindow) -> Bool {
        guard let responder = window?.firstResponder else { return false }
        if responder is NSTextView { return true }
        if let field = responder as? NSTextField {
            return field.isEditable || field.isSelectable
        }
        return false
    }

    static func editSelector(for event: NSEvent) -> Selector? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else {
            return nil
        }
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        switch key {
        case "a": return #selector(NSText.selectAll(_:))
        case "c": return #selector(NSText.copy(_:))
        case "v": return #selector(NSText.paste(_:))
        case "x": return #selector(NSText.cut(_:))
        case "z":
            if flags.contains(.shift) {
                return NSSelectorFromString("redo:")
            }
            return NSSelectorFromString("undo:")
        default: return nil
        }
    }

    /// 供 `NSTextField` / `NSSecureTextField` 子类在 `performKeyEquivalent` 中调用。
    @discardableResult
    static func performEditKeyEquivalent(with event: NSEvent, on field: NSTextField) -> Bool {
        guard let selector = editSelector(for: event) else { return false }
        if let editor = field.currentEditor(), editor.tryToPerform(selector, with: field) {
            return true
        }
        if field.tryToPerform(selector, with: field) {
            return true
        }
        return NSApp.sendAction(selector, to: nil, from: field)
    }

    static func performEditAction(for event: NSEvent) -> Bool {
        guard let selector = editSelector(for: event) else { return false }
        send(selector)
        return true
    }

    @ViewBuilder
    static func previewSelectionButtons() -> some View {
        Button("全选") {
            send(#selector(NSText.selectAll(_:)))
        }
        .keyboardShortcut("a", modifiers: .command)

        Button("复制") {
            send(#selector(NSText.copy(_:)))
        }
        .keyboardShortcut("c", modifiers: .command)
    }

    @ViewBuilder
    static func pasteboardButtons() -> some View {
        Button("全选") {
            send(#selector(NSText.selectAll(_:)))
        }
        .keyboardShortcut("a", modifiers: .command)

        Button("剪切") {
            send(#selector(NSText.cut(_:)))
        }
        .keyboardShortcut("x", modifiers: .command)

        Button("复制") {
            send(#selector(NSText.copy(_:)))
        }
        .keyboardShortcut("c", modifiers: .command)

        Button("粘贴") {
            send(#selector(NSText.paste(_:)))
        }
        .keyboardShortcut("v", modifiers: .command)
    }
}

/// 当 SwiftUI TextField 获得焦点时，拦截 Cmd+A/C/V/X 并转发给当前 field editor。
struct TextEditingKeyMonitor: NSViewRepresentable {
    let isActive: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PassThroughKeyMonitorNSView {
        let view = PassThroughKeyMonitorNSView()
        context.coordinator.install(on: view)
        return view
    }

    func updateNSView(_ nsView: PassThroughKeyMonitorNSView, context: Context) {
        context.coordinator.isActive = isActive
    }

    final class Coordinator {
        var isActive = false
        private var monitor: Any?

        func install(on view: NSView) {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event)
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard isActive else { return event }
            guard TextEditingCommands.performEditAction(for: event) else { return event }
            return nil
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

/// 当 field editor（SwiftUI TextField）为第一响应者时，拦截 Cmd+A/C/V/X 并转发。
/// 适用于独立窗口等无法依赖 FocusState + `TextEditingKeyMonitor` 的场景。
struct FieldEditorTextEditingKeyMonitor: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PassThroughKeyMonitorNSView {
        let view = PassThroughKeyMonitorNSView()
        context.coordinator.install(on: view)
        return view
    }

    func updateNSView(_ nsView: PassThroughKeyMonitorNSView, context: Context) {}

    final class Coordinator {
        private var monitor: Any?

        func install(on view: NSView) {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event)
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard TextEditingCommands.isFieldEditorFirstResponder() else { return event }
            guard TextEditingCommands.performEditAction(for: event) else { return event }
            return nil
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

/// 当 `NSTextView` / 可选文本框为第一响应者时拦截 ⌘A/C/V/X/Z。
/// 用于 AI 气泡 `.textSelection`、自定义 `NSTextView` 等：避免被文件列表的剪贴板 Command 抢走。
struct TextInputEditingKeyMonitor: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PassThroughKeyMonitorNSView {
        let view = PassThroughKeyMonitorNSView()
        context.coordinator.install(on: view)
        return view
    }

    func updateNSView(_ nsView: PassThroughKeyMonitorNSView, context: Context) {}

    final class Coordinator {
        private var monitor: Any?

        func install(on view: NSView) {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event)
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard TextEditingCommands.isTextInputFirstResponder() else { return event }
            guard TextEditingCommands.performEditAction(for: event) else { return event }
            return nil
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

/// 仅用于挂载键盘监听，不参与鼠标命中测试。
final class PassThroughKeyMonitorNSView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - AppKit 可编辑文本框（⌘C/V/X/A/Z）

/// `NSAlert` accessory / 模态对话框里的标准 `NSTextField` 往往收不到编辑菜单快捷键。
/// 新建可编辑 AppKit 输入框时用本工厂，勿直接用裸 `NSTextField` / `NSSecureTextField`。
enum KeyEquivalentTextFields {
    static func plain(frame: NSRect) -> NSTextField {
        KeyEquivalentTextField(frame: frame)
    }

    static func secure(frame: NSRect) -> NSSecureTextField {
        KeyEquivalentSecureTextField(frame: frame)
    }
}

final class KeyEquivalentTextField: NSTextField {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if TextEditingCommands.performEditKeyEquivalent(with: event, on: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class KeyEquivalentSecureTextField: NSSecureTextField {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if TextEditingCommands.performEditKeyEquivalent(with: event, on: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// SwiftUI 包装：支持 ⌘V/C/X/A，以及明文 / 掩码切换（设置窗等）。
struct KeyEquivalentAPIKeyField: NSViewRepresentable {
    @Binding var text: String
    var isVisible: Bool
    var placeholder: String
    var onSubmit: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    func makeNSView(context: Context) -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        context.coordinator.install(in: container, isVisible: isVisible, placeholder: placeholder)
        context.coordinator.applyText(text, force: true)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onSubmit = onSubmit
        context.coordinator.rebuildIfNeeded(
            in: nsView,
            isVisible: isVisible,
            placeholder: placeholder
        )
        context.coordinator.applyText(text, force: false)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var onSubmit: (() -> Void)?
        private var field: NSTextField?
        private var isVisible = false
        private var isApplying = false

        init(text: Binding<String>, onSubmit: (() -> Void)?) {
            self.text = text
            self.onSubmit = onSubmit
        }

        func install(in container: NSView, isVisible: Bool, placeholder: String) {
            rebuildIfNeeded(in: container, isVisible: isVisible, placeholder: placeholder)
        }

        func rebuildIfNeeded(in container: NSView, isVisible: Bool, placeholder: String) {
            if field != nil, self.isVisible == isVisible {
                field?.placeholderString = placeholder
                return
            }
            self.isVisible = isVisible
            let current = field?.stringValue ?? text.wrappedValue
            field?.removeFromSuperview()

            let next: NSTextField = isVisible
                ? KeyEquivalentTextFields.plain(frame: .zero)
                : KeyEquivalentTextFields.secure(frame: .zero)
            next.translatesAutoresizingMaskIntoConstraints = false
            next.isBordered = true
            next.isBezeled = true
            next.bezelStyle = .roundedBezel
            next.isEditable = true
            next.isSelectable = true
            // 长 Key 保持单行，超出宽度横向滚动，禁止换行撑高表单。
            next.usesSingleLineMode = true
            next.lineBreakMode = .byClipping
            next.maximumNumberOfLines = 1
            if let cell = next.cell as? NSTextFieldCell {
                cell.wraps = false
                cell.isScrollable = true
            }
            next.font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            next.placeholderString = placeholder
            next.delegate = self
            next.stringValue = current
            next.target = self
            next.action = #selector(submitFromField(_:))

            container.subviews.forEach { $0.removeFromSuperview() }
            container.addSubview(next)
            NSLayoutConstraint.activate([
                next.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                next.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                next.topAnchor.constraint(equalTo: container.topAnchor),
                next.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                next.heightAnchor.constraint(equalToConstant: 22),
            ])
            field = next
        }

        func applyText(_ value: String, force: Bool) {
            guard let field else { return }
            if !force, field.stringValue == value { return }
            if field.currentEditor() != nil, !force { return }
            isApplying = true
            field.stringValue = value
            isApplying = false
        }

        func controlTextDidChange(_ obj: Notification) {
            guard !isApplying, let field else { return }
            text.wrappedValue = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit?()
                return true
            }
            return false
        }

        @objc private func submitFromField(_ sender: Any?) {
            onSubmit?()
        }
    }
}
