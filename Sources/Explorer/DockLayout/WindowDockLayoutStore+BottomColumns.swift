import CoreGraphics
import Foundation

enum BottomSplitResult: Equatable {
    case split
    case merged
    case rejectedTooNarrow
    case rejectedNeedMoreTabs
    case rejectedAtLimit
    case rejected
}

extension WindowDockLayoutStore {
    /// 单列最小宽度（拆分与拖拽下限）。
    static let minimumBottomColumnWidth: CGFloat = 160

    var maxBottomColumns: Int {
        document.maxBottomColumns
    }

    var bottomHostMode: PanelHostMode {
        let mode = document.bottom.hostMode
        return mode == .columns ? .columns : .tabs
    }

    var bottomColumns: [PanelColumn] {
        document.bottom.columns ?? []
    }

    func setMaxBottomColumns(_ value: Int) {
        var doc = document
        doc.maxBottomColumns = min(max(value, 2), 4)
        if var columns = doc.bottom.columns, columns.count > doc.maxBottomColumns {
            // 超出上限：从右向左合并进最后一列
            while columns.count > doc.maxBottomColumns {
                let last = columns.removeLast()
                columns[columns.count - 1].tabs.orderedIDs.append(contentsOf: last.tabs.orderedIDs)
                if columns[columns.count - 1].tabs.selectedID == nil {
                    columns[columns.count - 1].tabs.selectedID = last.tabs.selectedID
                }
            }
            normalizeColumnRatios(&columns)
            doc.bottom.columns = columns
        }
        replaceDocument(doc)
    }

    func canSplitBottom(availableWidth: CGFloat, addingColumns: Int = 1) -> Bool {
        let current = bottomHostMode == .columns ? bottomColumns.count : 1
        let target = current + addingColumns
        guard target <= maxBottomColumns else { return false }
        guard availableWidth / CGFloat(target) >= Self.minimumBottomColumnWidth else { return false }
        if bottomHostMode == .tabs {
            return (document.bottom.tabs?.orderedIDs.count ?? 0) >= 2
        }
        // columns：焦点列至少 2 个 tab 才能再拆出一列
        guard let focus = focusedBottomColumn() else { return false }
        return focus.tabs.orderedIDs.count >= 2
    }

    @discardableResult
    func splitBottomColumn(availableWidth: CGFloat) -> BottomSplitResult {
        guard canSplitBottom(availableWidth: availableWidth, addingColumns: 1) else {
            let current = bottomHostMode == .columns ? bottomColumns.count : 1
            if current >= maxBottomColumns { return .rejectedAtLimit }
            if availableWidth / CGFloat(current + 1) < Self.minimumBottomColumnWidth {
                return .rejectedTooNarrow
            }
            return .rejectedNeedMoreTabs
        }

        var doc = document
        if doc.bottom.hostMode != .columns {
            return splitTabsToTwoColumns(in: &doc)
        }
        return splitFocusedColumn(in: &doc, availableWidth: availableWidth)
    }

    @discardableResult
    func mergeBottomColumnsToTabs() -> BottomSplitResult {
        guard bottomHostMode == .columns, let columns = document.bottom.columns, !columns.isEmpty else {
            return .rejected
        }
        var doc = document
        var ordered: [PanelInstanceID] = []
        var selected: PanelInstanceID?
        let focusID = focusedBottomColumnID
        for column in columns {
            ordered.append(contentsOf: column.tabs.orderedIDs)
            if column.id == focusID {
                selected = column.tabs.selectedID
            }
        }
        if selected == nil {
            selected = columns.last?.tabs.selectedID ?? ordered.first
        }
        // 去重保序
        var seen = Set<PanelInstanceID>()
        ordered = ordered.filter { seen.insert($0).inserted }

        doc.bottom.hostMode = .tabs
        doc.bottom.tabs = PanelTabGroup(orderedIDs: ordered, selectedID: selected)
        doc.bottom.columns = nil
        focusedBottomColumnID = nil
        replaceDocument(doc)
        return .merged
    }

    func selectBottomInstance(_ id: PanelInstanceID, inColumn columnID: DockColumnID? = nil) {
        var doc = document
        if doc.bottom.hostMode == .columns, var columns = doc.bottom.columns {
            let targetColumnID = columnID ?? columns.first(where: { $0.tabs.orderedIDs.contains(id) })?.id
            for i in columns.indices {
                if columns[i].id == targetColumnID {
                    columns[i].tabs.selectedID = id
                    focusedBottomColumnID = columns[i].id
                }
            }
            doc.bottom.columns = columns
            doc.bottom.isVisible = true
            replaceDocument(doc)
            return
        }
        var tabs = doc.bottom.tabs ?? .empty
        tabs.selectedID = id
        doc.bottom.tabs = tabs
        doc.bottom.isVisible = true
        replaceDocument(doc)
    }

    func setBottomColumnWidthRatio(leftIndex: Int, leftRatio: Double) {
        var ratios = bottomColumns.map(\.widthRatio)
        guard ratios.indices.contains(leftIndex),
              ratios.indices.contains(leftIndex + 1) else { return }
        let rightIndex = leftIndex + 1
        let pairSum = ratios[leftIndex] + ratios[rightIndex]
        let minRatio = 0.12
        let clampedLeft = min(max(leftRatio, minRatio), pairSum - minRatio)
        ratios[leftIndex] = clampedLeft
        ratios[rightIndex] = pairSum - clampedLeft
        applyBottomColumnWidthRatios(ratios)
    }

    /// 拖拽松手后一次性写入，避免每帧 `replaceDocument`。
    func applyBottomColumnWidthRatios(_ ratios: [Double]) {
        var doc = document
        guard var columns = doc.bottom.columns, columns.count == ratios.count else { return }
        for i in columns.indices {
            columns[i].widthRatio = ratios[i]
        }
        normalizeColumnRatios(&columns)
        doc.bottom.columns = columns
        replaceDocument(doc)
    }

    /// 仅在内存中调整一对列宽比，供拖拽过程使用（不写 Store）。
    static func livePairWidthRatios(
        _ ratios: [Double],
        leftIndex: Int,
        leftRatio: Double
    ) -> [Double] {
        var next = ratios
        guard next.indices.contains(leftIndex),
              next.indices.contains(leftIndex + 1) else { return ratios }
        let rightIndex = leftIndex + 1
        let pairSum = next[leftIndex] + next[rightIndex]
        let minRatio = 0.12
        let clampedLeft = min(max(leftRatio, minRatio), pairSum - minRatio)
        next[leftIndex] = clampedLeft
        next[rightIndex] = pairSum - clampedLeft
        let sum = next.reduce(0, +)
        guard sum > 0 else { return next }
        return next.map { $0 / sum }
    }

    func focusedBottomColumn() -> PanelColumn? {
        let columns = bottomColumns
        if let id = focusedBottomColumnID, let match = columns.first(where: { $0.id == id }) {
            return match
        }
        return columns.first
    }

    func kinds(inColumn column: PanelColumn) -> [PanelKind] {
        column.tabs.orderedIDs.compactMap { document.instance(for: $0)?.kind }
    }

    func selectedKind(inColumn column: PanelColumn) -> PanelKind? {
        if let id = column.tabs.selectedID {
            return document.instance(for: id)?.kind
        }
        return kinds(inColumn: column).first
    }

    // MARK: - Private split helpers

    private func splitTabsToTwoColumns(
        in doc: inout WindowDockLayout
    ) -> BottomSplitResult {
        let tabs = doc.bottom.tabs ?? .empty
        guard tabs.orderedIDs.count >= 2 else { return .rejectedNeedMoreTabs }

        let selected = tabs.selectedID ?? tabs.orderedIDs.last
        var leftIDs = tabs.orderedIDs.filter { $0 != selected }
        var rightIDs: [PanelInstanceID] = selected.map { [$0] } ?? []
        if rightIDs.isEmpty, let last = leftIDs.popLast() {
            rightIDs = [last]
        }
        guard !leftIDs.isEmpty, !rightIDs.isEmpty else { return .rejectedNeedMoreTabs }

        let left = PanelColumn(
            id: UUID(),
            tabs: PanelTabGroup(orderedIDs: leftIDs, selectedID: leftIDs.first),
            widthRatio: 0.5
        )
        let right = PanelColumn(
            id: UUID(),
            tabs: PanelTabGroup(orderedIDs: rightIDs, selectedID: rightIDs.first),
            widthRatio: 0.5
        )
        doc.bottom.hostMode = .columns
        doc.bottom.columns = [left, right]
        doc.bottom.tabs = nil
        focusedBottomColumnID = right.id
        replaceDocument(doc)
        return .split
    }

    private func splitFocusedColumn(
        in doc: inout WindowDockLayout,
        availableWidth: CGFloat
    ) -> BottomSplitResult {
        guard var columns = doc.bottom.columns else { return .rejected }
        guard columns.count < doc.maxBottomColumns else { return .rejectedAtLimit }
        guard availableWidth / CGFloat(columns.count + 1) >= Self.minimumBottomColumnWidth else {
            return .rejectedTooNarrow
        }

        let focusIndex = columns.firstIndex(where: { $0.id == focusedBottomColumnID }) ?? 0
        var focus = columns[focusIndex]
        guard focus.tabs.orderedIDs.count >= 2 else { return .rejectedNeedMoreTabs }

        let selected = focus.tabs.selectedID ?? focus.tabs.orderedIDs.last
        var remain = focus.tabs.orderedIDs.filter { $0 != selected }
        var moved: [PanelInstanceID] = selected.map { [$0] } ?? []
        if moved.isEmpty, let last = remain.popLast() {
            moved = [last]
        }
        guard !remain.isEmpty, !moved.isEmpty else { return .rejectedNeedMoreTabs }

        focus.tabs = PanelTabGroup(orderedIDs: remain, selectedID: remain.first)
        columns[focusIndex] = focus

        let newColumn = PanelColumn(
            id: UUID(),
            tabs: PanelTabGroup(orderedIDs: moved, selectedID: moved.first),
            widthRatio: focus.widthRatio / 2
        )
        columns[focusIndex].widthRatio = focus.widthRatio / 2
        columns.insert(newColumn, at: focusIndex + 1)
        normalizeColumnRatios(&columns)

        doc.bottom.columns = columns
        focusedBottomColumnID = newColumn.id
        replaceDocument(doc)
        return .split
    }

    private func normalizeColumnRatios(_ columns: inout [PanelColumn]) {
        let sum = columns.reduce(0.0) { $0 + $1.widthRatio }
        guard sum > 0 else {
            let equal = 1.0 / Double(max(columns.count, 1))
            for i in columns.indices { columns[i].widthRatio = equal }
            return
        }
        for i in columns.indices {
            columns[i].widthRatio /= sum
        }
    }
}
