import AppKit
import Combine
import Foundation

extension Notification.Name {
    /// 设置里改动 AI 行为偏好（自动切换模式 / 应用建议确认等）后广播，各窗 controller 从 UserDefaults 重载。
    static let aiChatPreferencesDidChange = Notification.Name("Explorer.aiChatPreferencesDidChange")
}

/// 多窗口 AI 控制器注册表：历史仍共享 `AISessionStore`，当前对话态按 Explorer 窗口隔离。
@MainActor
final class ActiveWindowAICenter: ObservableObject {
    static let shared = ActiveWindowAICenter()

    /// key 弱引用 layout；value 强引用该窗 controller（生命周期由 ContentView `@StateObject` 持有）。
    private let chatsByLayout = NSMapTable<ExplorerWindowLayoutState, AIChatController>.weakToStrongObjects()

    private init() {}

    func register(_ chat: AIChatController, for layout: ExplorerWindowLayoutState) {
        chatsByLayout.setObject(chat, forKey: layout)
        objectWillChange.send()
    }

    func chat(for layout: ExplorerWindowLayoutState) -> AIChatController? {
        chatsByLayout.object(forKey: layout)
    }

    var keyWindowChat: AIChatController? {
        guard let layout = ActiveWindowLayoutCenter.shared.keyWindowLayout else { return nil }
        return chat(for: layout)
    }

    /// Bridge / CLI / 无显式 layout 时：preferred → key window → 任一已注册 → 进程级兜底 `shared`。
    func resolveChat(preferredLayout: ExplorerWindowLayoutState? = nil) -> AIChatController {
        if let preferredLayout, let chat = chat(for: preferredLayout) {
            return chat
        }
        if let keyWindowChat {
            return keyWindowChat
        }
        if let any = chatsByLayout.objectEnumerator()?.allObjects.first as? AIChatController {
            return any
        }
        return AIChatController.shared
    }

    static func postPreferencesDidChange() {
        NotificationCenter.default.post(name: .aiChatPreferencesDidChange, object: nil)
    }
}
