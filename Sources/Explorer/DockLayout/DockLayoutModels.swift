import Foundation

/// 可停靠区域（v0：仅右侧与底部）。
enum DockRegionID: String, Codable, CaseIterable, Identifiable, Sendable {
    case trailing
    case bottom

    var id: String { rawValue }
}

/// 区域宿主模式。
enum PanelHostMode: String, Codable, CaseIterable, Sendable {
    case tabs
    case stack
    case columns
}

/// 业务面板类型。
enum PanelKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case preview
    case snippets
    case git
    case output
    case ai

    var id: String { rawValue }

    /// 单例 kind：全局至多一个实例。
    var isSingleton: Bool {
        switch self {
        case .preview, .snippets, .git, .ai: return true
        case .output: return false
        }
    }

    /// Output 全局实例上限（v0.1：Dock 单实例；Job 仍可多开）。
    static let maxOutputInstances = 1

    /// 进入右侧时是否强制 tabs。
    /// Output 仍强制 tabs（终端更适合单页）；AI 允许 stack，与 Preview 等按标签顺序上下堆叠。
    var forcesTrailingTabs: Bool {
        switch self {
        case .output: return true
        case .preview, .snippets, .git, .ai: return false
        }
    }
}

/// 嵌入宿主时的面板顶栏密度：tabs/columns 宿主已有标签关闭时用 `.hostEmbedded`。
enum DockPanelChromeDensity: Equatable, Sendable {
    case full
    case hostEmbedded

    var showsCollapseAndClose: Bool {
        switch self {
        case .full: return true
        case .hostEmbedded: return false
        }
    }

    var showsKindTitle: Bool {
        switch self {
        case .full: return true
        case .hostEmbedded: return false
        }
    }
}

typealias PanelInstanceID = UUID
typealias DockColumnID = UUID

/// 跨版本稳定的默认实例 ID（迁移与新建单例时复用）。
enum DockStableInstanceID {
    static let preview = UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
    static let snippets = UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!
    static let git = UUID(uuidString: "A1000000-0000-4000-8000-000000000003")!
    static let output = UUID(uuidString: "A1000000-0000-4000-8000-000000000004")!
    static let ai = UUID(uuidString: "A1000000-0000-4000-8000-000000000006")!

    static func singleton(for kind: PanelKind) -> PanelInstanceID? {
        switch kind {
        case .preview: return preview
        case .snippets: return snippets
        case .git: return git
        case .ai: return ai
        case .output: return nil
        }
    }
}

struct PanelSizeHint: Codable, Equatable, Sendable {
    var heightPoints: Double?
    var heightRatio: Double?
    var columnWidthRatio: Double?

    static let empty = PanelSizeHint()
}

struct PanelInstance: Codable, Equatable, Identifiable, Sendable {
    var id: PanelInstanceID
    var kind: PanelKind
    var title: String?
    var isContentCollapsed: Bool
    var preferredSize: PanelSizeHint
    /// 预留：Output job/session 等特化载荷（P0 不使用）。
    var kindPayloadJSON: String?

    init(
        id: PanelInstanceID,
        kind: PanelKind,
        title: String? = nil,
        isContentCollapsed: Bool = false,
        preferredSize: PanelSizeHint = .empty,
        kindPayloadJSON: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.isContentCollapsed = isContentCollapsed
        self.preferredSize = preferredSize
        self.kindPayloadJSON = kindPayloadJSON
    }
}

struct PanelTabGroup: Codable, Equatable, Sendable {
    var orderedIDs: [PanelInstanceID]
    var selectedID: PanelInstanceID?

    static let empty = PanelTabGroup(orderedIDs: [], selectedID: nil)
}

struct PanelStack: Codable, Equatable, Sendable {
    /// 自上而下。
    var orderedIDs: [PanelInstanceID]

    static let empty = PanelStack(orderedIDs: [])
}

struct PanelColumn: Codable, Equatable, Identifiable, Sendable {
    var id: DockColumnID
    var tabs: PanelTabGroup
    var widthRatio: Double
}

struct DockRegionSize: Codable, Equatable, Sendable {
    var trailingWidth: Double?
    var bottomHeight: Double?
    var isBottomContentCollapsed: Bool?

    static let empty = DockRegionSize()
}

struct DockRegion: Codable, Equatable, Identifiable, Sendable {
    var id: DockRegionID
    var isVisible: Bool
    var hostMode: PanelHostMode
    var tabs: PanelTabGroup?
    var stack: PanelStack?
    var columns: [PanelColumn]?
    var regionSize: DockRegionSize
}

/// 关闭右侧整栏前记住的期望组合（对应原 lastShow*）。
struct TrailingDesiredSnapshot: Codable, Equatable, Sendable {
    var preview: Bool
    var snippets: Bool
    var git: Bool

    static let `default` = TrailingDesiredSnapshot(preview: true, snippets: true, git: false)
}

/// 面板关闭后仍保留的尺寸/折叠偏好（P0 兼容原 UserDefaults 行为）。
struct DockTrailingSizeCache: Codable, Equatable, Sendable {
    var previewSnippetsSplitRatio: Double
    var gitPanelHeight: Double
    var previewCollapsed: Bool
    var snippetsCollapsed: Bool
    var gitCollapsed: Bool

    static let `default` = DockTrailingSizeCache(
        previewSnippetsSplitRatio: 0.55,
        gitPanelHeight: 200,
        previewCollapsed: false,
        snippetsCollapsed: false,
        gitCollapsed: false
    )
}

/// 窗口级停靠布局文档（权威持久化）。
struct WindowDockLayout: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var instances: [String: PanelInstance]
    var trailing: DockRegion
    var bottom: DockRegion
    /// 与 `RightPanelMode.auto` 对齐；运行期模式键仍可单独同步跨窗。
    var rightPanelAutoHide: Bool
    var maxBottomColumns: Int
    var lastTrailingDesired: TrailingDesiredSnapshot
    /// 关闭态面板的尺寸缓存（旧文档缺字段时视为 default）。
    var trailingSizeCache: DockTrailingSizeCache?
    /// 各 kind 上次所在区域（关闭后再打开时优先落点；旧文档缺字段视为空）。
    var lastPreferredRegionByKind: [String: DockRegionID]?

    static let currentSchemaVersion = 1
    static let defaultMaxBottomColumns = 2

    var resolvedTrailingSizeCache: DockTrailingSizeCache {
        get { trailingSizeCache ?? .default }
        set { trailingSizeCache = newValue }
    }

    func preferredRegion(for kind: PanelKind) -> DockRegionID? {
        lastPreferredRegionByKind?[kind.rawValue]
    }

    mutating func rememberPreferredRegion(_ region: DockRegionID, for kind: PanelKind) {
        var map = lastPreferredRegionByKind ?? [:]
        map[kind.rawValue] = region
        lastPreferredRegionByKind = map
    }

    func instance(for id: PanelInstanceID) -> PanelInstance? {
        instances[id.uuidString]
    }

    func instanceID(for kind: PanelKind) -> PanelInstanceID? {
        for (_, instance) in instances where instance.kind == kind {
            return instance.id
        }
        return nil
    }

    func hasKind(_ kind: PanelKind) -> Bool {
        instances.values.contains { $0.kind == kind }
    }

    mutating func upsertInstance(_ instance: PanelInstance) {
        instances[instance.id.uuidString] = instance
    }

    mutating func removeInstance(id: PanelInstanceID) {
        instances.removeValue(forKey: id.uuidString)
        trailing.stack?.orderedIDs.removeAll { $0 == id }
        if var tabs = trailing.tabs {
            tabs.orderedIDs.removeAll { $0 == id }
            if tabs.selectedID == id {
                tabs.selectedID = tabs.orderedIDs.first
            }
            trailing.tabs = tabs
        }
        if var tabs = bottom.tabs {
            tabs.orderedIDs.removeAll { $0 == id }
            if tabs.selectedID == id {
                tabs.selectedID = tabs.orderedIDs.first
            }
            bottom.tabs = tabs
        }
        if var columns = bottom.columns {
            for i in columns.indices {
                columns[i].tabs.orderedIDs.removeAll { $0 == id }
                if columns[i].tabs.selectedID == id {
                    columns[i].tabs.selectedID = columns[i].tabs.orderedIDs.first
                }
            }
            columns.removeAll { $0.tabs.orderedIDs.isEmpty }
            if columns.count <= 1 {
                let tabs = columns.first?.tabs ?? .empty
                bottom.hostMode = .tabs
                bottom.tabs = tabs
                bottom.columns = nil
            } else {
                let sum = columns.reduce(0.0) { $0 + $1.widthRatio }
                if sum > 0 {
                    for i in columns.indices {
                        columns[i].widthRatio /= sum
                    }
                }
                bottom.columns = columns
            }
        }
    }
}

extension WindowDockLayout {
    /// P0 默认：右侧 Preview+Snippets stack；底部 Output 实例存在但区域默认隐藏。
    static func makeDefault() -> WindowDockLayout {
        var instances: [String: PanelInstance] = [:]

        let preview = PanelInstance(id: DockStableInstanceID.preview, kind: .preview)
        let snippets = PanelInstance(id: DockStableInstanceID.snippets, kind: .snippets)
        let output = PanelInstance(id: DockStableInstanceID.output, kind: .output)
        instances[preview.id.uuidString] = preview
        instances[snippets.id.uuidString] = snippets
        instances[output.id.uuidString] = output

        let trailing = DockRegion(
            id: .trailing,
            isVisible: true,
            hostMode: .stack,
            tabs: nil,
            stack: PanelStack(orderedIDs: [preview.id, snippets.id]),
            columns: nil,
            regionSize: DockRegionSize(trailingWidth: 320, bottomHeight: nil, isBottomContentCollapsed: nil)
        )

        // Output 实例在 instances 表中，但不挂到底部宿主；「显示终端」或显式移入时再挂载。
        // 否则隐藏底部时若已占位 Output，侧栏「移到底部」会把终端一并带出来。
        let bottom = DockRegion(
            id: .bottom,
            isVisible: false,
            hostMode: .tabs,
            tabs: .empty,
            stack: nil,
            columns: nil,
            regionSize: DockRegionSize(
                trailingWidth: nil,
                bottomHeight: 200,
                isBottomContentCollapsed: false
            )
        )

        return WindowDockLayout(
            schemaVersion: currentSchemaVersion,
            instances: instances,
            trailing: trailing,
            bottom: bottom,
            rightPanelAutoHide: true,
            maxBottomColumns: defaultMaxBottomColumns,
            lastTrailingDesired: .default,
            trailingSizeCache: .default,
            lastPreferredRegionByKind: nil
        )
    }
}
