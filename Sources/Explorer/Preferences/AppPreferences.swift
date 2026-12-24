import FileList
import Foundation

/// 应用偏好键注册表（单一命名空间；持久化键字符串仅在此与 `FileListStorageKeys` 定义）。
enum AppPreferences {
    /// FileList 模块键（字符串源：`FileListStorageKeys`）。
    enum FileList {
        static let preferences = FileListStorageKeys.preferences
        static let secondaryPreferences = FileListStorageKeys.secondaryPreferences
        static let legacyColumns = FileListStorageKeys.legacyColumns
        static let viewMode = FileListStorageKeys.viewMode
        static let thumbnailCellSize = FileListStorageKeys.thumbnailCellSize
        static let rowHoverHighlight = FileListStorageKeys.rowHoverHighlight
    }

    /// 进程会话恢复（崩溃后安全启动）。
    enum Session {
        /// 上次进程是否正常退出；为 false 表示可能崩溃/强杀。
        static let exitedCleanly = "explorer.session.exitedCleanly"
    }

    /// 窗口与面板布局。
    enum Layout {
        static let showPreview = "showPreview"
        static let showSnippets = "showSnippets"
        static let showGit = "showGit"
        /// 整栏隐藏前记住的各侧栏组合，再次打开右栏时恢复（避免总是强制开预览）。
        static let lastRightPanelShowPreview = "rightPanel.lastShowPreview"
        static let lastRightPanelShowSnippets = "rightPanel.lastShowSnippets"
        static let lastRightPanelShowGit = "rightPanel.lastShowGit"
        /// 右侧面板模式：pinned 固定显示 / auto 自动隐藏（默认）。
        static let rightPanelMode = "rightPanel.mode"
        static let previewSnippetsSplitRatio = "previewSnippetsSplitRatio"
        static let previewPanelWidth = "previewPanelWidth"
        static let gitPanelHeight = "gitPanelHeight"
        static let leftPanelMode = "leftPanelMode"
        static let leftPanelLastVisibleMode = "leftPanelLastVisibleMode"
        static let leftPanelSidebarWidth = "leftPanelSidebarWidth"
        static let lastOpenedPath = "lastOpenedPath"
        static let dualPaneEnabled = "dualPane.enabled"
        static let dualPaneSplitRatio = "dualPane.splitRatio"
        static let dualPaneSecondaryPath = "dualPane.secondaryPath"
        /// 窗口停靠布局文档（schema v1 JSON）；权威源，取代散落 showPreview 等键的写入。
        static let dockLayoutV1 = "dock.layout.v1"

        /// 副栏右栏偏好（主栏继续用上方无后缀键）。
        enum Pane {
            static let secondarySeeded = "rightPanel.secondary.seeded"
            static let secondaryShowPreview = "rightPanel.secondary.showPreview"
            static let secondaryShowSnippets = "rightPanel.secondary.showSnippets"
            static let secondaryShowGit = "rightPanel.secondary.showGit"
            static let secondaryPreviewPanelWidth = "rightPanel.secondary.previewPanelWidth"
            static let secondaryPreviewSnippetsSplitRatio = "rightPanel.secondary.previewSnippetsSplitRatio"
            static let secondaryGitPanelHeight = "rightPanel.secondary.gitPanelHeight"
            static let secondaryPreviewContentCollapsed = "rightPanel.secondary.previewContentCollapsed"
            static let secondarySnippetsContentCollapsed = "rightPanel.secondary.snippetsContentCollapsed"
            static let secondaryGitContentCollapsed = "rightPanel.secondary.gitContentCollapsed"
            static let secondaryLastShowPreview = "rightPanel.secondary.lastShowPreview"
            static let secondaryLastShowSnippets = "rightPanel.secondary.lastShowSnippets"
            static let secondaryLastShowGit = "rightPanel.secondary.lastShowGit"
        }
    }

    /// 输出/片段面板折叠与尺寸。
    enum Panels {
        static let outputVisible = "snippets.outputPanelVisible"
        static let outputHeight = "snippets.outputPanelHeight"
        static let snippetsContentCollapsed = "snippets.contentCollapsed"
        static let outputContentCollapsed = "snippets.outputPanelContentCollapsed"
        static let previewContentCollapsed = "snippets.previewContentCollapsed"
        static let gitContentCollapsed = "git.contentCollapsed"
    }

    /// Snippets 执行与展示偏好。
    enum Snippets {
        static let pinRecentlyExecuted = "snippets.pinRecentlyExecuted"
        static let maxConcurrentJobs = "snippets.maxConcurrentJobs"
        static let autoShowOutputPanelOnShellRun = "snippets.autoShowOutputPanel"
        static let confirmDestructive = "snippets.confirmDestructive"
        static let displayMode = "snippets.displayMode"
        static let outputColorScheme = "snippets.outputColorScheme"
    }

    /// 预览与 Quick Look 相关。
    enum Preview {
        static let customRules = "preview.customRules"
        static let browserSameTypeOnly = "previewBrowser.sameTypeOnly"
        static let codeShowLineNumbers = "preview.codeShowLineNumbers"
        static let doubleClickAction = "preview.doubleClickAction"
        static let externalOpenAction = "preview.externalOpenAction"
        static let archiveDoubleClickAction = "preview.archiveDoubleClickAction"
        static let externalMultiImageOpen = "preview.externalMultiImageOpen"
        /// 选中目录时是否在预览面板列出子项；默认关闭。
        static let folderContents = "preview.folderContents"
        /// 文件列表悬停时显示轻量只读预览；默认关闭。
        static let hoverPreviewEnabled = "preview.hoverPreviewEnabled"
    }

    /// 目录元数据。
    enum Directory {
        static let autoCalculateDirectorySizes = "autoCalculateDirectorySizes"
        static let useIconPreview = "useIconPreview"
    }

    /// 通用 Explorer 行为。
    enum General {
        static let windowSnapEnabled = "windowSnapEnabled"
        static let blankDoubleClickAction = "blankDoubleClickAction"
        static let interfaceLanguage = ModuleLocalization.preferenceKey
        /// 外部打开目录时复用前台窗，不新建窗口/标签。
        static let singleWindowMode = "singleWindowMode"
    }

    /// 顶栏搜索与内容搜索。
    enum Search {
        static let mode = "explorer.search.mode"
        static let contentFilterJSON = "explorer.search.contentFilterJSON"
    }

    /// JSON / Data 持久化 blob。
    enum Data {
        static let favorites = "favoriteLocations"
        static let trashRestoreRecords = "trashRestoreRecords"
    }

    /// 顶部工具栏自定义布局。
    enum Toolbar {
        static let layoutConfig = "toolbar.layoutConfig"
    }

    /// 快捷键偏好。
    enum Shortcuts {
        static let globalToggleEnabled = "shortcuts.globalToggleEnabled"
        static let globalToggleKeyCode = "shortcuts.globalToggleKeyCode"
        static let globalToggleModifiers = "shortcuts.globalToggleModifiers"
        static let copyPathKeyCode = "shortcuts.copyPathKeyCode"
        static let copyPathModifiers = "shortcuts.copyPathModifiers"
        static let previewTextEditKeyCode = "shortcuts.previewTextEditKeyCode"
        static let previewTextEditModifiers = "shortcuts.previewTextEditModifiers"
    }

    /// 快捷命令面板。
    enum CommandPalette {
        static let recents = "commandPalette.recents"
    }

    /// 远程服务器连接。
    enum RemoteServer {
        static let recentBookmarks = "remoteServer.recentBookmarks"
    }

    /// 「打开方式」最近使用记录（按文件扩展名分桶）。
    enum OpenWith {
        static let recentsByType = "openWith.recentsByType"
    }

    /// 操作录制偏好。
    enum OperationRecording {
        static let generalizePaths = "operationRecording.generalizePaths"
        static let showBanner = "operationRecording.showBanner"
    }

    /// Git 集成。
    enum Git {
        static let customExecutablePath = "git.customExecutablePath"
    }

    /// AI 助手（供应商列表存 Application Support JSON；Key 在 Keychain）。
    enum AI {
        /// 默认模型选择 JSON（`AIDefaultModelSelection`）。
        static let defaultModels = "ai.defaultModels"
        /// 兼容提示：providers 文件名（实际路径见 `AIProviderStore`）。
        static let providersFileName = "ai-providers.json"
        /// API Key 明文文件（Application Support，重装可复用；不进钥匙串以免冷启动弹密码框）。
        static let apiKeysFileName = "ai-api-keys.json"
        /// 任务模式不匹配时是否自动切换（否则弹出确认横幅）。
        static let autoSwitchChatMode = "ai.autoSwitchChatMode"
        /// 上次选用的任务模式 rawValue。
        static let lastChatMode = "ai.lastChatMode"
        /// 应用 AI 文件操作建议前是否需要确认（默认 true；未写入时视为 true）。
        static let requireActionApproval = "ai.requireActionApproval"
        /// 写入覆盖等文件变更是否需要确认（默认 true；未写入时视为 true）。
        static let requireFileOpApproval = "ai.requireFileOpApproval"
        /// 是否启用任务验收闭环（默认 true；未写入时视为 true）。
        static let taskAcceptanceEnabled = "ai.taskAcceptanceEnabled"
        /// 本机结果自动续跑轮次上限（设置页滑条，默认 8，范围 1…40）。
        static let taskAcceptanceMaxRounds = "ai.taskAcceptanceMaxRounds"
        /// TAP 证据模糊时是否用预览截图 + Vision 模型辅助 Judge（默认 false）。
        static let taskAcceptanceVisionEnabled = "ai.taskAcceptanceVisionEnabled"
        /// 流程模式：规划完成后是否自动开始执行（默认 false，先确认草案）。
        static let workflowAutoStartAfterPlan = "ai.workflowAutoStartAfterPlan"
        /// 流程节点通过后默认推进方式：`automatic` / `manual`（默认 automatic）。
        static let workflowDefaultAdvanceMode = "ai.workflowDefaultAdvanceMode"
        /// 流程规划优先命中规则库（默认 true）。
        static let workflowPreferRuleLibrary = "ai.workflowPreferRuleLibrary"
        /// 流程成功后自动写入规则库（默认 false）。
        static let workflowAutoSaveOnSuccess = "ai.workflowAutoSaveOnSuccess"
        /// 规则库相似匹配阈值 0…1（默认 0.25，存为 Double）。
        static let workflowRuleMatchThreshold = "ai.workflowRuleMatchThreshold"
        /// AI 对话内引导/验收侧栏宽度（pt）。
        static let guidanceSidebarWidth = "ai.guidanceSidebarWidth"
        /// AI 对话内引导/验收侧栏是否折叠。
        static let guidanceSidebarCollapsed = "ai.guidanceSidebarCollapsed"
        /// 用户强制打开引导侧栏（无流程/验收内容时也可显示空态）。
        static let guidanceSidebarForceVisible = "ai.guidanceSidebarForceVisible"
        /// Skills 意图匹配模式：`off` / `suggest` / `auto`。
        static let skillMatchMode = "ai.skillMatchMode"
        /// 对话框是否开启「按意图匹配技能」（默认 false：普通对话）。
        static let skillIntentMatchEnabled = "ai.skillIntentMatchEnabled"
        /// auto 模式置信度阈值（0…1，默认 0.75）。
        static let skillAutoConfidence = "ai.skillAutoConfidence"
        /// 永不自动推荐的 skill id 列表。
        static let skillBlacklist = "ai.skillBlacklist"
        /// 联网检索门控：`off` / `suggest` / `auto`。
        static let webResearchGate = "ai.webResearchGate"
        /// 会话默认联网模式：`off` / `light` / `deep`。
        static let webResearchDefaultMode = "ai.webResearchDefaultMode"
    }
}

/// 兼容旧调用方；新代码请使用 `AppPreferences`。
enum ExplorerAppSettings {
    static let showPreviewKey = AppPreferences.Layout.showPreview
    static let showSnippetsKey = AppPreferences.Layout.showSnippets
    static let previewSnippetsSplitRatioKey = AppPreferences.Layout.previewSnippetsSplitRatio
    static let outputPanelVisibleKey = AppPreferences.Panels.outputVisible
    static let outputPanelHeightKey = AppPreferences.Panels.outputHeight
    static let pinRecentlyExecutedSnippetsKey = AppPreferences.Snippets.pinRecentlyExecuted
    static let maxConcurrentJobsKey = AppPreferences.Snippets.maxConcurrentJobs
    static let autoShowOutputPanelOnShellRunKey = AppPreferences.Snippets.autoShowOutputPanelOnShellRun
    static let confirmDestructiveSnippetsKey = AppPreferences.Snippets.confirmDestructive
    static let snippetsDisplayModeKey = AppPreferences.Snippets.displayMode
    static let snippetsContentCollapsedKey = AppPreferences.Panels.snippetsContentCollapsed
    static let outputPanelContentCollapsedKey = AppPreferences.Panels.outputContentCollapsed
    static let previewContentCollapsedKey = AppPreferences.Panels.previewContentCollapsed
    static let windowSnapEnabledKey = AppPreferences.General.windowSnapEnabled
    static let customPreviewRulesKey = AppPreferences.Preview.customRules
    static let previewBrowserSameTypeOnlyKey = AppPreferences.Preview.browserSameTypeOnly
    static let codePreviewShowLineNumbersKey = AppPreferences.Preview.codeShowLineNumbers
    static let blankDoubleClickActionKey = AppPreferences.General.blankDoubleClickAction
    static let previewPanelWidthKey = AppPreferences.Layout.previewPanelWidth
    static let leftPanelModeKey = AppPreferences.Layout.leftPanelMode
    static let leftPanelLastVisibleModeKey = AppPreferences.Layout.leftPanelLastVisibleMode
    static let leftPanelSidebarWidthKey = AppPreferences.Layout.leftPanelSidebarWidth
    static let lastOpenedPathKey = AppPreferences.Layout.lastOpenedPath
    static let favoritesKey = AppPreferences.Data.favorites
    static let trashRestoreRecordsKey = AppPreferences.Data.trashRestoreRecords
}
