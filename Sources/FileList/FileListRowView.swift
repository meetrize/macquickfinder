import AppKit
import Foundation

final class FileListRowView: NSTableRowView {
    /// 缓存值；绘制时优先根据表格列布局实时计算，保证列宽拖拽中高亮同步。
    var contentBackgroundMaxX: CGFloat? {
        didSet {
            guard oldValue != contentBackgroundMaxX else { return }
            needsDisplay = true
        }
    }
    var isDropTargetRow = false {
        didSet {
            guard oldValue != isDropTargetRow else { return }
            needsDisplay = true
        }
    }
    var isHoverHighlighted = false {
        didSet {
            guard oldValue != isHoverHighlighted else { return }
            needsDisplay = true
        }
    }
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        if #available(macOS 11.0, *) {
            selectionHighlightStyle = .none
        }
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 改名框可越过名称列绘制；默认 hitTest 只认 cell.bounds，需把溢出区域也交给输入框。
    override func hitTest(_ point: NSPoint) -> NSView? {
        for subview in subviews {
            guard let cell = subview as? NSTableCellView else { continue }
            guard let field = cell.subviews.compactMap({ $0 as? FileListInlineRenameField }).first,
                  !field.isHidden
            else { continue }
            let pointInField = field.convert(point, from: self)
            if field.bounds.contains(pointInField) {
                return field.hitTest(pointInField) ?? field
            }
        }
        return super.hitTest(point)
    }
    
    override func drawBackground(in dirtyRect: NSRect) {
        let clipped = contentClip(of: dirtyRect)
        guard !clipped.isEmpty else { return }
        super.drawBackground(in: clipped)
        
        if isHoverHighlighted, !isSelected, !isDropTargetRow {
            let insetRect = clipped.insetBy(dx: 1, dy: 1)
            FileListRowHoverStyle.fillColor(for: effectiveAppearance).setFill()
            if insetRect.width > 2, insetRect.height > 2 {
                NSBezierPath(roundedRect: insetRect, xRadius: 4, yRadius: 4).fill()
            } else {
                clipped.fill()
            }
        }
        
        guard isDropTargetRow else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
        clipped.fill()
    }
    
    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        let clipped = contentClip(of: dirtyRect)
        guard !clipped.isEmpty else { return }
        let color = isEmphasized
            ? NSColor.selectedContentBackgroundColor
            : NSColor.unemphasizedSelectedContentBackgroundColor
        color.setFill()
        
        // Finder 风格：选中高亮采用轻微导角，避免整块直角背景过于生硬。
        let insetRect = clipped.insetBy(dx: 1, dy: 1)
        if insetRect.width > 2, insetRect.height > 2 {
            NSBezierPath(roundedRect: insetRect, xRadius: 4, yRadius: 4).fill()
        } else {
            clipped.fill()
        }
    }
    
    private func contentClip(of dirtyRect: NSRect) -> NSRect {
        guard let maxX = resolvedContentMaxX(), maxX < bounds.maxX else {
            return dirtyRect
        }
        let contentRect = NSRect(
            x: bounds.minX,
            y: bounds.minY,
            width: max(0, maxX - bounds.minX),
            height: bounds.height
        )
        return NSIntersectionRect(dirtyRect, contentRect)
    }
    
    private func resolvedContentMaxX() -> CGFloat? {
        // 列宽拖拽中会每帧 invalidate + 走实时列缘；容器拉宽时优先用缓存，
        // 避免 drawSelection 里查询未完成布局的 column rect 画出撕裂蓝条。
        if let contentBackgroundMaxX {
            return contentBackgroundMaxX
        }
        guard let tableView = enclosingTableView() else {
            return nil
        }

        var lastDataColumnIndex: Int?
        for (index, column) in tableView.tableColumns.enumerated() {
            guard !FileListPaddingColumn.isPadding(column), !column.isHidden else { continue }
            lastDataColumnIndex = index
        }
        guard let lastDataColumnIndex else { return nil }

        let maxXInTable = tableView.rect(ofColumn: lastDataColumnIndex).maxX
        return convert(NSPoint(x: maxXInTable, y: 0), from: tableView).x
    }
    
    private func enclosingTableView() -> NSTableView? {
        var view: NSView? = self
        while let current = view {
            if let tableView = current as? NSTableView {
                return tableView
            }
            view = current.superview
        }
        return nil
    }
}
