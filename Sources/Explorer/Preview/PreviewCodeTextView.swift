import AppKit

/// 文本预览视图，支持只读选区/复制与编辑模式下的剪切/粘贴。
final class PreviewCodeTextView: NSTextView {
    var onInteractionStateChanged: (() -> Void)?
    var onTextContentChanged: (() -> Void)?
    var allowsEditing = false

    override func didChangeText() {
        super.didChangeText()
        guard allowsEditing else { return }
        onTextContentChanged?()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            // 延后通知，避免抢/让焦点时同步触发 SwiftUI 预览绑定刷新拖慢地址栏。
            DispatchQueue.main.async { [weak self] in
                self?.onInteractionStateChanged?()
            }
        }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            DispatchQueue.main.async { [weak self] in
                self?.onInteractionStateChanged?()
            }
        }
        return resigned
    }

    override func selectAll(_ sender: Any?) {
        guard !string.isEmpty else { return }
        setSelectedRange(NSRange(location: 0, length: (string as NSString).length))
    }

    override func copy(_ sender: Any?) {
        let range = selectedRange()
        guard range.length > 0 else { return }
        if allowsEditing {
            super.copy(sender)
            return
        }
        let text = (string as NSString).substring(with: range)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    override func cut(_ sender: Any?) {
        guard allowsEditing else { return }
        super.cut(sender)
    }

    override func paste(_ sender: Any?) {
        guard allowsEditing else { return }
        // 强制纯文本，避免粘贴 RTF/HTML 污染语法着色字体与颜色。
        pasteAsPlainText(sender)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu(title: "")
        let range = selectedRange()
        guard range.length > 0 else { return menu }
        let selected = (string as NSString).substring(with: range)
        guard !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return menu }

        menu.addItem(NSMenuItem.separator())
        let item = NSMenuItem(
            title: L10n.AI.Preview.sendToAI,
            action: #selector(sendSelectionToAI(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = selected
        menu.addItem(item)
        return menu
    }

    @objc private func sendSelectionToAI(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        Task { @MainActor in
            AIBridge.sendPreviewSelection(text, filePath: nil)
        }
    }
}
