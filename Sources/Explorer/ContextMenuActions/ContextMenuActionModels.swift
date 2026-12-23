import Foundation
import FileList

/// 右键出现的表面（可多选）。
enum ContextMenuSurface: String, Codable, CaseIterable, Identifiable, Sendable {
    case file
    case folder
    case blank

    var id: String { rawValue }
}

/// 相对内置菜单的插入锚点。
enum ContextMenuPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case top
    case afterBuiltinOpen
    case beforeSnippets
    case beforeServices
    case bottom

    var id: String { rawValue }

    /// 产品默认：插在 Snippets 之前。
    static let `default`: ContextMenuPlacement = .beforeSnippets
}

enum ContextMenuUnavailablePolicy: String, Codable, CaseIterable, Sendable {
    case hide
    case disable
}

enum ContextMenuConfirmPolicy: String, Codable, CaseIterable, Sendable {
    case never
    case always
    case destructiveOnly
}

enum ContextMenuSelectionCount: String, Codable, CaseIterable, Sendable {
    case exactlyOne
    case oneOrMore
    case twoOrMore
}

enum ContextMenuActionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case separator
    case openWithApp
    case runShell
    case runSnippet
    case revealInFinder
    case copyToPath
    case moveToPath

    var id: String { rawValue }
}

/// 「打开应用」语义（对齐工具栏）。
enum ContextMenuOpenAppMode: String, Codable, CaseIterable, Sendable {
    /// 用 App 打开选中项。
    case openSelection
    /// 仅启动 App，不传路径。
    case launchOnly
    /// 用 App 打开当前 cwd。
    case openCwd
}

enum ContextMenuShellWorkingDirectory: String, Codable, CaseIterable, Sendable {
    case currentDirectory
    case firstSelectionParent
    case fixedPath
}

/// 一条用户自定义右键菜单项。
struct ContextMenuActionItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var enabled: Bool
    var title: String
    var iconSFSymbol: String?
    var order: Int
    var placement: ContextMenuPlacement
    var targets: [ContextMenuSurface]
    /// 小写扩展名，不含点；空 = 不限。
    var extensions: [String]
    var nameRegex: String?
    var selectionCount: ContextMenuSelectionCount
    var unavailablePolicy: ContextMenuUnavailablePolicy
    var confirm: ContextMenuConfirmPolicy
    var actionKind: ContextMenuActionKind

    // openWithApp
    var applicationPath: String?
    var bundleIdentifier: String?
    var openAppMode: ContextMenuOpenAppMode

    // runShell
    var shellCommand: String?
    var shellWorkingDirectory: ContextMenuShellWorkingDirectory
    var shellFixedWorkingDirectory: String?

    // runSnippet
    var snippetID: UUID?

    // copy/move
    var destinationPath: String?
    var pickDestinationEachTime: Bool

    init(
        id: UUID = UUID(),
        enabled: Bool = true,
        title: String,
        iconSFSymbol: String? = nil,
        order: Int = 0,
        placement: ContextMenuPlacement = .default,
        targets: [ContextMenuSurface] = [.file, .folder],
        extensions: [String] = [],
        nameRegex: String? = nil,
        selectionCount: ContextMenuSelectionCount = .oneOrMore,
        unavailablePolicy: ContextMenuUnavailablePolicy = .hide,
        confirm: ContextMenuConfirmPolicy = .never,
        actionKind: ContextMenuActionKind = .runShell,
        applicationPath: String? = nil,
        bundleIdentifier: String? = nil,
        openAppMode: ContextMenuOpenAppMode = .openSelection,
        shellCommand: String? = nil,
        shellWorkingDirectory: ContextMenuShellWorkingDirectory = .currentDirectory,
        shellFixedWorkingDirectory: String? = nil,
        snippetID: UUID? = nil,
        destinationPath: String? = nil,
        pickDestinationEachTime: Bool = false
    ) {
        self.id = id
        self.enabled = enabled
        self.title = title
        self.iconSFSymbol = iconSFSymbol
        self.order = order
        self.placement = placement
        self.targets = targets
        self.extensions = extensions
        self.nameRegex = nameRegex
        self.selectionCount = selectionCount
        self.unavailablePolicy = unavailablePolicy
        self.confirm = confirm
        self.actionKind = actionKind
        self.applicationPath = applicationPath
        self.bundleIdentifier = bundleIdentifier
        self.openAppMode = openAppMode
        self.shellCommand = shellCommand
        self.shellWorkingDirectory = shellWorkingDirectory
        self.shellFixedWorkingDirectory = shellFixedWorkingDirectory
        self.snippetID = snippetID
        self.destinationPath = destinationPath
        self.pickDestinationEachTime = pickDestinationEachTime
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        title = try c.decode(String.self, forKey: .title)
        iconSFSymbol = try c.decodeIfPresent(String.self, forKey: .iconSFSymbol)
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        placement = try c.decodeIfPresent(ContextMenuPlacement.self, forKey: .placement) ?? .default
        targets = try c.decodeIfPresent([ContextMenuSurface].self, forKey: .targets) ?? [.file, .folder]
        extensions = try c.decodeIfPresent([String].self, forKey: .extensions) ?? []
        nameRegex = try c.decodeIfPresent(String.self, forKey: .nameRegex)
        selectionCount = try c.decodeIfPresent(ContextMenuSelectionCount.self, forKey: .selectionCount) ?? .oneOrMore
        unavailablePolicy = try c.decodeIfPresent(ContextMenuUnavailablePolicy.self, forKey: .unavailablePolicy) ?? .hide
        confirm = try c.decodeIfPresent(ContextMenuConfirmPolicy.self, forKey: .confirm) ?? .never
        actionKind = try c.decode(ContextMenuActionKind.self, forKey: .actionKind)
        applicationPath = try c.decodeIfPresent(String.self, forKey: .applicationPath)
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        openAppMode = try c.decodeIfPresent(ContextMenuOpenAppMode.self, forKey: .openAppMode) ?? .openSelection
        shellCommand = try c.decodeIfPresent(String.self, forKey: .shellCommand)
        shellWorkingDirectory = try c.decodeIfPresent(
            ContextMenuShellWorkingDirectory.self,
            forKey: .shellWorkingDirectory
        ) ?? .currentDirectory
        shellFixedWorkingDirectory = try c.decodeIfPresent(String.self, forKey: .shellFixedWorkingDirectory)
        snippetID = try c.decodeIfPresent(UUID.self, forKey: .snippetID)
        destinationPath = try c.decodeIfPresent(String.self, forKey: .destinationPath)
        pickDestinationEachTime = try c.decodeIfPresent(Bool.self, forKey: .pickDestinationEachTime) ?? false
    }
}

struct ContextMenuActionsFile: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var items: [ContextMenuActionItem]

    init(schemaVersion: Int = Self.currentSchemaVersion, items: [ContextMenuActionItem] = []) {
        self.schemaVersion = schemaVersion
        self.items = items
    }
}

/// 构建菜单时的上下文。
struct ContextMenuBuildContext: Equatable, Sendable {
    var surface: ContextMenuSurface
    /// 空白处为 []；行菜单为实际选中（已去掉 `..`）。
    var selectedItems: [FileItem]
    var cwd: String
}
