import Foundation

enum JobStatus: String, Codable {
    case queued
    case running
    case succeeded
    case failed
    case cancelled
}

enum JobSource: Equatable {
    case snippet(id: UUID, name: String)
    /// 通过菜单/快捷键打开输出面板时自动创建的交互式 Shell Tab。
    case shellSession
    /// 压缩 / 解压等归档操作。
    case archiveOperation
    /// 预览面板顶栏运行脚本文件。
    case previewScript(path: String)
    /// Git 面板触发的版本管理操作。
    case gitOperation(label: String)
    /// AI「应用建议」触发的 Shell 命令。
    case aiAction
}

struct JobRecord: Identifiable {
    let id: UUID
    var snippetName: String
    var displayCommand: String
    /// 变量展开后的可执行内容，供元数据栏编辑与重新执行。
    var expandedContent: String
    var workingDirectory: String?
    var source: JobSource
    var status: JobStatus
    var stdout: String
    var stderr: String
    var outputTruncated: Bool
    var exitCode: Int32?
    var startedAt: Date?
    var endedAt: Date?
    var process: Process?
    /// AI shell 溯源；非 AI Job 为 nil。
    var provenance: AIJobProvenance?
    /// 启动时记下的 PID（process 清空后仍可展示）。
    var recordedProcessID: Int32?

    var duration: TimeInterval? {
        guard let startedAt, let endedAt else { return nil }
        return endedAt.timeIntervalSince(startedAt)
    }

    var isActive: Bool {
        status == .queued || status == .running
    }

    var isAIAction: Bool {
        if case .aiAction = source { return true }
        return false
    }

    var displayTitle: String {
        if let title = provenance?.purposeTitle, !title.isEmpty {
            return title
        }
        return snippetName
    }
}
