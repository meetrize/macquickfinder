import AppKit
import Combine
import Foundation

/// 侧边栏「设备」列表的唯一数据源：监听系统卷的挂载 / 卸载 / 重命名，自动刷新列表。
@MainActor
final class SidebarDevicesStore: ObservableObject {
    static let shared = SidebarDevicesStore()

    @Published private(set) var devices: [SidebarVolume] = []

    private var hasStarted = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    private var refreshTask: Task<Void, Never>?

    private init() {}

    func start() {
        guard !hasStarted else { return }
        hasStarted = true

        // NSWorkspace 的卷通知只发给 workspace 自己的 notificationCenter，
        // 订阅 NotificationCenter.default 收不到，外接盘插入后侧边栏不会更新。
        let center = NSWorkspace.shared.notificationCenter
        let volumeNotificationNames: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
            NSWorkspace.didWakeNotification
        ]
        for name in volumeNotificationNames {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleRefresh()
                }
            }
            workspaceObservers.append(observer)
        }

        ConnectServerCenter.shared.$devicesRefreshToken
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleRefresh()
                }
            }
            .store(in: &cancellables)

        Task { await reloadAsync() }
    }

    func reload() {
        Task { await reloadAsync() }
    }

    /// 新卷挂载后系统枚举可能有延迟：立即刷新，并在 0.3s / 1.0s 合并重试（可取消，避免风暴叠加）。
    func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            await reloadAsync()
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await reloadAsync()
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            await reloadAsync()
        }
    }

    private func reloadAsync() async {
        let next = await Task.detached(priority: .utility) {
            SidebarVolumeLoader.load()
        }.value
        if next != devices {
            devices = next
        }
    }
}
