import FileList
import SwiftUI

private struct InterfaceLanguageRevisionKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// 语言 revision：变化时刷新文案。
    /// 切勿再用 `.id(revision)` 挂在 WindowGroup 根上——会拆掉窗口身份，表现为主窗突然关闭、进程仍在。
    var interfaceLanguageRevision: Int {
        get { self[InterfaceLanguageRevisionKey.self] }
        set { self[InterfaceLanguageRevisionKey.self] = newValue }
    }
}

/// 将用户界面语言偏好注入 SwiftUI 环境（只更新 locale/revision，不销毁视图/窗口身份）。
struct InterfaceLanguageEnvironmentModifier: ViewModifier {
    @ObservedObject private var settings = InterfaceLanguageSettings.shared

    func body(content: Content) -> some View {
        content
            .environment(\.locale, settings.locale)
            .environment(\.interfaceLanguageRevision, settings.revision)
    }
}

extension View {
    /// - Parameter forceRebuildIdentity: 已废弃，忽略；切勿再对 WindowGroup 根使用 `.id(revision)`。
    func applyInterfaceLanguageEnvironment(forceRebuildIdentity: Bool = false) -> some View {
        let _ = forceRebuildIdentity
        return modifier(InterfaceLanguageEnvironmentModifier())
    }
}
