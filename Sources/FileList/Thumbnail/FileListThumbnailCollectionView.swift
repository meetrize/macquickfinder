import AppKit

final class FileListThumbnailCollectionView: NSCollectionView {
    weak var interactionController: FileListThumbnailController?
    weak var servicesRequestor: (any FileListServicesMenuRequestor)?

    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        FileListDraggingDestinationSupport.validRequestor(
            servicesRequestor: servicesRequestor,
            sendType: sendType,
            returnType: returnType
        ) {
            super.validRequestor(forSendType: sendType, returnType: returnType)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let focused = super.becomeFirstResponder()
        if focused {
            interactionController?.handleCollectionFocusChanged(true)
        }
        return focused
    }
    
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            interactionController?.handleCollectionFocusChanged(false)
        }
        return resigned
    }
    
    // MARK: - NSDraggingDestination（比 delegate 更可靠，且能收到 exited 以清除高亮）
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        FileListDraggingDestinationSupport.standardDraggingUpdated {
            interactionController?.handleDraggingUpdated(sender) ?? []
        }
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        FileListDraggingDestinationSupport.standardDraggingUpdated {
            interactionController?.handleDraggingUpdated(sender) ?? []
        }
    }
    
    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard let sender, let controller = interactionController else {
            interactionController?.invalidateDropTarget()
            interactionController?.setCurrentDirectoryDropHighlight(false)
            return
        }
        // 进入 cell 子视图时可能误触发 exited；若指针仍在网格内则保持高亮
        let point = convert(sender.draggingLocation, from: nil)
        if bounds.contains(point) {
            _ = controller.handleDraggingUpdated(sender)
            return
        }
        controller.invalidateDropTarget()
        controller.setCurrentDirectoryDropHighlight(false)
    }
    
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        FileListDraggingDestinationSupport.standardPrepareForDragOperation {
            interactionController?.handleDraggingUpdated(sender) ?? []
        }
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        FileListDraggingDestinationSupport.standardPerformDragOperation {
            interactionController?.performDragOperation(sender) ?? false
        }
    }
    
    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        interactionController?.clearDropHighlightVisualOnly()
    }
    
    // MARK: - Mouse
    
    /// 解析点击坐标对应的 item；`indexPathForItem` 在自定义 cell 下常失效，需回退到布局 frame。
    func indexPath(at point: NSPoint) -> IndexPath? {
        FileListThumbnailCollectionLayoutSupport.indexPath(at: point, in: self)
    }
    
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let indexPath = indexPath(at: point) {
            handleItemMouseDown(event, indexPath: indexPath)
            return
        }
        interactionController?.handleBlankMouseDown(event)
    }
    
    override func mouseDragged(with event: NSEvent) {
        _ = interactionController?.handleMouseDragged(event)
        // 不透传 super，避免从文件项触发 NSCollectionView 框选；框选仅由空白区拖拽处理。
    }
    
    override func rightMouseDown(with event: NSEvent) {
        interactionController?.handleRightMouseDown(event)
    }
    
    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if indexPath(at: point) != nil {
            handleItemMouseUp(event)
            return
        }
        interactionController?.handleBlankMouseUp()
        super.mouseUp(with: event)
        interactionController?.finishPointerInteractionIfNeeded()
    }
    
    override func keyDown(with event: NSEvent) {
        if interactionController?.handleKeyDown(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if interactionController?.handleKeyUp(event) == true {
            return
        }
        super.keyUp(with: event)
    }

    override func selectAll(_ sender: Any?) {
        interactionController?.selectAllVisibleItems()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command),
           !flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.shift),
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            interactionController?.selectAllVisibleItems()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    
    func handleItemMouseDown(_ event: NSEvent, indexPath: IndexPath) {
        interactionController?.clearBlankDragState()
        
        if event.clickCount >= 2 {
            interactionController?.willHandleItemMouseDown(event, indexPath: indexPath)
            interactionController?.skipNextItemMouseUp = true
            interactionController?.openRow(at: indexPath, event: event)
            interactionController?.finishPointerInteractionIfNeeded()
            return
        }
        
        interactionController?.willHandleItemMouseDown(event, indexPath: indexPath)
        window?.makeFirstResponder(self)
        interactionController?.handleItemClickMouseDown(indexPath: indexPath, event: event)
        interactionController?.didHandleItemMouseDown(event)
    }
    
    func handleItemMouseUp(_ event: NSEvent) {
        if interactionController?.skipNextItemMouseUp == true {
            interactionController?.skipNextItemMouseUp = false
            interactionController?.finishPointerInteractionIfNeeded()
            return
        }
        
        let point = convert(event.locationInWindow, from: nil)
        let indexPath = indexPath(at: point)
        
        if let indexPath {
            let point = convert(event.locationInWindow, from: nil)
            interactionController?.armRenameEligibleAfterClickIfNeeded(event, indexPath: indexPath, pointInCollection: point)
        }
        interactionController?.finishPointerInteractionIfNeeded()
    }
}
