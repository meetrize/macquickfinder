import AppKit
import SwiftUI

/// 工具栏当前目录标题：单击切换目录名/完整路径；双击复制；拖动仍可移动窗口。
struct DirectoryToolbarTitleView: View {
    let directoryPath: String
    @Binding var showsFullPath: Bool
    var onCopiedPath: ((String) -> Void)? = nil

    private var fullPath: String {
        let trimmed = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return (trimmed as NSString).standardizingPath
    }

    private var basename: String {
        guard !fullPath.isEmpty else { return "MeoFind" }
        return PathDisplayAbbreviation.basename(for: fullPath)
    }

    private var tooltipText: String {
        fullPath.isEmpty ? "MeoFind" : fullPath
    }

    var body: some View {
        DirectoryToolbarTitleHost(
            fullPath: fullPath,
            basename: basename,
            showsFullPath: showsFullPath,
            tooltipText: tooltipText,
            accessibilityHint: L10n.Toolbar.DirectoryTitle.accessibilityHint,
            onToggleFullPath: {
                guard !fullPath.isEmpty else { return }
                showsFullPath.toggle()
            },
            onCopyFullPath: {
                guard !fullPath.isEmpty else { return }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(fullPath, forType: .string)
                onCopiedPath?(fullPath)
            }
        )
        // 按内容固有宽度占位；高度与工具栏控件对齐并垂直居中。
        .frame(maxWidth: 360, alignment: .leading)
        .frame(height: Self.toolbarTitleHeight)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tooltipText)
        .accessibilityHint(L10n.Toolbar.DirectoryTitle.accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    /// 与搜索控件同高，便于在 unifiedCompact 工具栏里视觉居中。
    private static let toolbarTitleHeight: CGFloat = DirectoryContentSearchToolbarMetrics.controlHeight + 2
}

private struct DirectoryToolbarTitleHost: NSViewRepresentable {
    var fullPath: String
    var basename: String
    var showsFullPath: Bool
    var tooltipText: String
    var accessibilityHint: String
    var onToggleFullPath: () -> Void
    var onCopyFullPath: () -> Void

    func makeNSView(context: Context) -> DirectoryToolbarTitleNSView {
        let view = DirectoryToolbarTitleNSView()
        view.onToggleFullPath = onToggleFullPath
        view.onCopyFullPath = onCopyFullPath
        return view
    }

    func updateNSView(_ nsView: DirectoryToolbarTitleNSView, context: Context) {
        nsView.onToggleFullPath = onToggleFullPath
        nsView.onCopyFullPath = onCopyFullPath
        nsView.apply(
            fullPath: fullPath,
            basename: basename,
            showsFullPath: showsFullPath,
            tooltipText: tooltipText,
            accessibilityHint: accessibilityHint
        )
    }
}

private final class DirectoryToolbarTitleNSView: NSView {
    var onToggleFullPath: (() -> Void)?
    var onCopyFullPath: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let titleFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    private var fullPath = ""
    private var basename = "MeoFind"
    private var showsFullPath = false
    private var pendingToggleWork: DispatchWorkItem?
    private var isTrackingMouse = false

    private let dragThreshold: CGFloat = 4

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        label.font = titleFont
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.isSelectable = false
        label.isEditable = false
        label.drawsBackground = false
        label.isBezeled = false
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.cell?.usesSingleLineMode = true
        label.refusesFirstResponder = true
        addSubview(label)
    }

    /// 命中始终落在本视图，便于区分单击与窗口拖动；子 label 只负责绘制。
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(
        fullPath: String,
        basename: String,
        showsFullPath: Bool,
        tooltipText: String,
        accessibilityHint: String
    ) {
        self.fullPath = fullPath
        self.basename = basename
        self.showsFullPath = showsFullPath
        toolTip = tooltipText
        setAccessibilityLabel(tooltipText)
        setAccessibilityHelp(accessibilityHint)
        refreshDisplayedText()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // 在工具栏槽位内垂直居中文字（NSTextField 默认偏上）。
        let fitting = label.sizeThatFits(
            NSSize(width: max(bounds.width, 1), height: CGFloat.greatestFiniteMagnitude)
        )
        let labelHeight = max(ceil(fitting.height), ceil(titleFont.boundingRectForFont.height))
        let clampedHeight = min(labelHeight, bounds.height)
        // 光学微调：系统字重视觉重心略偏上，下移 0.5pt。
        let y = ((bounds.height - clampedHeight) * 0.5 - 0.5).rounded(.toNearestOrAwayFromZero)
        label.frame = NSRect(
            x: 0,
            y: max(0, y),
            width: bounds.width,
            height: clampedHeight
        )
        refreshDisplayedText()
    }

    override var intrinsicContentSize: NSSize {
        let attributes: [NSAttributedString.Key: Any] = [.font: titleFont]
        let preferredText: String
        if showsFullPath, !fullPath.isEmpty {
            // 先按完整路径理想宽度要空间，layout 时再按实际 bounds 缩略。
            preferredText = fullPath
        } else if !label.stringValue.isEmpty {
            preferredText = label.stringValue
        } else {
            preferredText = basename
        }
        let width = PathDisplayAbbreviation.textWidth(preferredText, attributes: attributes)
        let height = DirectoryContentSearchToolbarMetrics.controlHeight + 2
        return NSSize(width: min(max(width, 48), 360), height: height)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }

        // 已在等待双击判定时又按下：交给后续 mouseUp 的 clickCount。
        pendingToggleWork?.cancel()
        pendingToggleWork = nil

        let start = event.locationInWindow
        isTrackingMouse = true
        var didStartWindowDrag = false

        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking,
            handler: { [weak self] tracked, stop in
                guard let self, let tracked else {
                    stop.pointee = true
                    return
                }

                if tracked.type == .leftMouseDragged {
                    let dx = tracked.locationInWindow.x - start.x
                    let dy = tracked.locationInWindow.y - start.y
                    if hypot(dx, dy) >= self.dragThreshold {
                        didStartWindowDrag = true
                        stop.pointee = true
                        // 用初始 mouseDown 事件启动窗口拖动，保留系统拖移手感。
                        window.performDrag(with: event)
                    }
                    return
                }

                if tracked.type == .leftMouseUp {
                    stop.pointee = true
                    self.isTrackingMouse = false
                    guard !didStartWindowDrag else { return }
                    self.handleClick(tracked)
                }
            }
        )

        if didStartWindowDrag {
            isTrackingMouse = false
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func handleClick(_ event: NSEvent) {
        if event.clickCount >= 2 {
            pendingToggleWork?.cancel()
            pendingToggleWork = nil
            onCopyFullPath?()
            return
        }

        let work = DispatchWorkItem { [weak self] in
            self?.onToggleFullPath?()
        }
        pendingToggleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func refreshDisplayedText() {
        let text: String
        if fullPath.isEmpty {
            text = "MeoFind"
        } else if showsFullPath {
            let width = max(bounds.width, 40)
            text = PathDisplayAbbreviation.fit(fullPath, maxWidth: width, font: titleFont)
        } else {
            text = basename
        }
        if label.stringValue != text {
            label.stringValue = text
            invalidateIntrinsicContentSize()
        }
    }
}
